"""Offline BAAI/bge-small-zh-v1.5 conversion. See README.md for provenance."""
import argparse
import hashlib
import json
import os
import tempfile
from pathlib import Path

os.environ["HF_HUB_OFFLINE"] = "1"
APP = Path(__file__).resolve().parents[2]
ASSETS = APP / "android/app/src/uitest/assets/semantic"
HASHES = {
    "config.json": "3853a7979202c348751b753e36f579c41d8da7d36af617d3d907e1fc9b441f2a",
    "model.safetensors": "354763b9b1357bc9c44f62c6be2276321081ed2567773608c0d0785b61d5a026",
    "tokenizer.json": "48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26",
}
INPUTS = ["input_ids", "attention_mask", "token_type_ids"]


def export(source):
    for name, sha in HASHES.items():
        with (source / name).open("rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != sha:
                raise ValueError(f"Unexpected source file: {name}")
    data = json.loads((source / "tokenizer.json").read_text(encoding="utf8"))
    vocab = data["model"]["vocab"]
    tokens = sorted(vocab, key=vocab.get)
    assert [vocab[t] for t in tokens] == list(range(21128))
    ASSETS.mkdir(parents=True, exist_ok=True)
    (ASSETS / "vocab.txt").write_text("\n".join(tokens) + "\n", encoding="utf8", newline="\n")
    print("Vocab ready:", len(tokens), data["normalizer"])

    import numpy as np
    import onnx
    import onnxruntime as ort
    import torch
    from onnxruntime.quantization import QuantType, quantize_dynamic
    from transformers import BertModel

    torch.set_num_threads(2)

    class Embeddings(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.bert = BertModel.from_pretrained(
                source, local_files_only=True, attn_implementation="eager"
            )

        def forward(self, input_ids, attention_mask, token_type_ids):
            mask = (1.0 - attention_mask[:, None, None, :].float()) * -10000.0
            output = self.bert(input_ids, attention_mask=mask, token_type_ids=token_type_ids)
            return torch.nn.functional.normalize(output.last_hidden_state[:, 0], dim=-1)

    model = Embeddings().eval()
    ids = torch.tensor([[101, 100, 102]])
    with tempfile.TemporaryDirectory() as tmp, torch.no_grad():
        fp = Path(tmp) / "fp.onnx"
        quant = Path(tmp) / "bge.onnx"
        torch.onnx.export(
            model, (ids, torch.ones_like(ids), torch.zeros_like(ids)), str(fp),
            opset_version=17, dynamo=False, input_names=INPUTS, output_names=["embeddings"],
            dynamic_axes={**{n: {0: "batch", 1: "length"} for n in INPUTS},
                          "embeddings": {0: "batch"}},
        )
        quantize_dynamic(str(fp), str(quant), weight_type=QuantType.QInt8, per_channel=True,
                         reduce_range=True,
                         op_types_to_quantize=["MatMul", "Gather"])
        graph = onnx.load(str(quant))
        assert any(n.op_type == "MatMulInteger" for n in graph.graph.node)
        onnx.checker.check_model(graph)
        options = ort.SessionOptions()
        options.intra_op_num_threads = 2
        session = ort.InferenceSession(str(quant), options, providers=["CPUExecutionProvider"])
        for node in session.get_inputs() + session.get_outputs():
            print(node.name, node.type, node.shape)
        assert [n.name for n in session.get_inputs()] == INPUTS
        for batch, length in [(1, 2), (1, 9), (2, 17), (1, 128)]:
            ids = torch.arange(length).repeat(batch, 1) + 500
            ids[:, 0], ids[:, -1] = 101, 102
            mask = torch.ones_like(ids)
            if batch > 1:
                mask[-1, -3:] = 0
            args = (ids, mask, torch.zeros_like(ids))
            ref = model(*args).numpy()
            result = session.run(None, dict(zip(INPUTS, (t.numpy() for t in args))))[0]
            assert result.shape == (batch, 512) and result.dtype == np.float32
            np.testing.assert_allclose(np.linalg.norm(result, axis=1), 1, atol=1e-5)
            print(batch, length, "int8 vs float cosine", (ref * result).sum(axis=1))
            assert (ref * result).sum(axis=1).min() > .95
        dest = ASSETS / "bge.onnx"
        dest.write_bytes(quant.read_bytes())
        print(dest, dest.stat().st_size, hashlib.sha256(dest.read_bytes()).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    export(parser.parse_args().source)
