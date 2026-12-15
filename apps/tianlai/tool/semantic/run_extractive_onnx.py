"""Run a local extractive QA ONNX model on prepare's input JSONL.

The checkpoint must provide start_logits/end_logits and have a trained
no-answer score at the initial special token. Use the matching tokenizer.json.
The runner uses both outputs from that special token as the rejection score.
"""
import argparse
import json
import math
import os
from pathlib import Path

if os.name == "nt" and os.environ.get("ORT_LIB"):
    runtime = os.add_dll_directory(os.environ["ORT_LIB"])

from evaluate_extractive_evidence import utf16_length


def choose_span(row, offsets, sequence_ids, start, end):
    if len(offsets) != len(sequence_ids) or len(start) != len(offsets) or len(end) != len(offsets):
        raise ValueError("Span scores and tokenizer positions must have the same length")
    if not offsets or sequence_ids[0] is not None:
        raise ValueError("Expected the rejection token at position zero")
    if not all(math.isfinite(x) for values in (start, end) for x in values):
        raise ValueError("Non-finite span score")
    best = start[0] + end[0]
    interval = None
    context = row["context"]
    eligible = [i for i, (lo, hi) in enumerate(offsets)
                if sequence_ids[i] == 1 and 0 <= lo < hi <= len(context)]
    for pos, i in enumerate(eligible):
        for j in eligible[pos:]:
            lo, hi = offsets[i][0], offsets[j][1]
            score = start[i] + end[j]
            if score > best and lo < hi and context[lo:hi].strip():
                best = score
                interval = lo, hi
    if interval is None:
        return {"id": row["id"], "decision": "abstain"}
    lo, hi = interval
    return {
        "id": row["id"], "decision": "answer", "sourceId": row["sourceId"],
        "start": utf16_length(context[:lo]), "end": utf16_length(context[:hi]),
        "quote": context[lo:hi],
    }


def run(model, tokenizer_file, rows, max_length):
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer

    tokenizer = Tokenizer.from_file(str(tokenizer_file))
    tokenizer.no_truncation()
    tokenizer.no_padding()
    cls_tokens = {tokenizer.token_to_id(name) for name in ("[CLS]", "<s>")} - {None}
    fields = {"input_ids": "ids", "attention_mask": "attention_mask", "token_type_ids": "type_ids"}
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    session = ort.InferenceSession(str(model), options, providers=["CPUExecutionProvider"])
    names = ["start_logits", "end_logits"]
    if not set(names) <= {output.name for output in session.get_outputs()}:
        raise ValueError("This checkpoint does not expose extractive QA start and end outputs")
    inputs = session.get_inputs()
    if (not {"input_ids", "attention_mask"} <= {item.name for item in inputs} or
            any(item.name not in fields or item.type not in ("tensor(int64)", "tensor(int32)")
                for item in inputs)):
        raise ValueError("Expected standard integer tokenizer inputs")
    for row in rows:
        tokens = tokenizer.encode(row["question"], row["context"])
        if not tokens.ids or tokens.ids[0] not in cls_tokens:
            raise ValueError("Expected [CLS] or <s> at the start of the pair")
        if len(tokens.ids) > max_length:
            raise ValueError(f"Context exceeds the token limit for {row['id']}")
        feed = {
            item.name: np.asarray([getattr(tokens, fields[item.name])],
                                  dtype=np.int64 if item.type == "tensor(int64)" else np.int32)
            for item in inputs
        }
        start, end = session.run(names, feed)
        if start.shape != (1, len(tokens.ids)) or end.shape != start.shape:
            raise ValueError("Expected one start and one end score per token")
        yield choose_span(row, tokens.offsets, tokens.sequence_ids, start[0], end[0])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("model", "tokenizer", "inputs", "predictions"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--max-length", type=int, default=384)
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.inputs.read_text(encoding="utf8").splitlines() if line]
    try:
        predictions = list(run(args.model, args.tokenizer, rows, args.max_length))
    except ValueError as error:
        parser.error(str(error))
    args.predictions.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in predictions),
        encoding="utf8",
    )


if __name__ == "__main__":
    main()
