"""Offline CPU benchmark only. Set TIANLAI_BGE_DIR to a local copy of
BAAI/bge-small-zh-v1.5 (HF 7999e1d3359715c523056ef9478215996d62a620).
The three files below are the only model inputs. No hub or remote code.
Input via stdin: [eligible synthetic facts, questions]. Output: ranks/timings.
"""
import contextlib
import hashlib
import json
import os
from pathlib import Path
import sys
from time import perf_counter

start = perf_counter()
os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
                  TOKENIZERS_PARALLELISM="false")
with contextlib.redirect_stdout(sys.stderr):
    import torch
    from transformers import BertConfig, BertModel
    from tokenizers import Tokenizer
    from safetensors.torch import load_file

root = Path(os.environ["TIANLAI_BGE_DIR"])
for name, digest in {
    "model.safetensors": "354763b9b1357bc9c44f62c6be2276321081ed2567773608c0d0785b61d5a026",
    "tokenizer.json": "48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26",
    "config.json": "3853a7979202c348751b753e36f579c41d8da7d36af617d3d907e1fc9b441f2a",
}.items():
    with (root / name).open("rb") as src:
        if hashlib.file_digest(src, "sha256").hexdigest() != digest:
            raise ValueError("Unexpected model file: " + name)

torch.set_num_threads(2)
tokenizer = Tokenizer.from_file(str(root / "tokenizer.json"))
tokenizer.enable_padding()
model = BertModel(BertConfig.from_json_file(str(root / "config.json")))
weights = load_file(root / "model.safetensors")
# Recent transformers versions derive this fixed sequence internally.
if "embeddings.position_ids" not in model.state_dict():
    weights.pop("embeddings.position_ids", None)
model.load_state_dict(weights, strict=True)
del weights
model.eval()
loaded = perf_counter()


@torch.inference_mode()
def encode(texts):
    rows = tokenizer.encode_batch(texts)
    tokens = torch.tensor([row.ids for row in rows])
    mask = torch.tensor([row.attention_mask for row in rows])
    hidden = model(input_ids=tokens, attention_mask=mask).last_hidden_state
    return torch.nn.functional.normalize(hidden[:, 0], dim=1)


docs, queries = json.load(sys.stdin)
begin = perf_counter()
vectors = torch.cat([encode(docs[i:i+16]) for i in range(0, len(docs), 16)])
indexed = perf_counter()
elapsed, ranks = [], []
for query in queries:
    tick = perf_counter()
    scores = vectors @ encode([query])[0]
    ids = scores.argsort(descending=True, stable=True)[:5].tolist()
    ranks.append([[i, scores[i].item()] for i in ids])
    elapsed.append(1000 * (perf_counter() - tick))
elapsed.sort()
print(json.dumps(dict(
    ranks=ranks, load_ms=round(1000*(loaded-start)),
    index_ms=round(1000*(indexed-begin)), queries=len(queries),
    p50_ms=round(elapsed[len(elapsed)//2], 2),
    p95_ms=round(elapsed[(95*len(elapsed)-1)//100], 2),
    torch=torch.__version__, threads=torch.get_num_threads(),
)))
