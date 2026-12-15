"""Evaluate local query/passage ranking on fixed synthetic answerability pairs.

Supply only a trusted local ONNX single-logit cross-encoder and its matching
tokenizer.json. No Hugging Face client or repository code runs here.

Verified artifact targets for the multilingual MiniLM experiment:
https://huggingface.co/cross-encoder/mmarco-mMiniLMv2-L12-H384-v1
onnx/model_quint8_avx2.onnx  6c2513767fb63d008a4377bef7a7a3555433d9436342bb53e35a3a72ffc52d4b
tokenizer.json  62c24cdc13d4c9952d63718d6c9fa4c287974249e16b7ade6d5a85e7bbb75626
"""
import argparse
from collections import defaultdict
import math
from pathlib import Path
import time

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

from evaluate_memory_support import Encoder, blind_pairs, old_pairs


class Reranker:
    def __init__(self, model: Path, tokenizer: Path, max_length: int = 128):
        self.tokenizer = Tokenizer.from_file(str(tokenizer))
        pad = next(
            (token for token in ("<pad>", "[PAD]") if self.tokenizer.token_to_id(token) is not None),
            None,
        )
        if pad is None:
            raise ValueError("Tokenizer is missing a padding token")
        self.tokenizer.enable_padding(pad_id=self.tokenizer.token_to_id(pad), pad_token=pad)
        self.tokenizer.enable_truncation(max_length=max_length)

        options = ort.SessionOptions()
        options.intra_op_num_threads = 2
        self.session = ort.InferenceSession(str(model), options, providers=["CPUExecutionProvider"])
        self.inputs = {node.name: node.type for node in self.session.get_inputs()}
        if (not {"input_ids", "attention_mask"} <= self.inputs.keys()
                or self.inputs.keys() - {"input_ids", "attention_mask", "token_type_ids"}
                or set(self.inputs.values()) - {"tensor(int64)", "tensor(int32)"}
                or len(self.session.get_outputs()) != 1):
            raise ValueError("Expected one output and standard integer tokenizer inputs")

    def scores(self, pairs):
        result = []
        for start in range(0, len(pairs), 16):
            batch = self.tokenizer.encode_batch(pairs[start:start + 16])
            fields = {"input_ids": "ids", "attention_mask": "attention_mask",
                      "token_type_ids": "type_ids"}
            inputs = {
                name: np.asarray([getattr(sample, fields[name]) for sample in batch],
                                 dtype=np.int64 if kind == "tensor(int64)" else np.int32)
                for name, kind in self.inputs.items()
            }
            logits = self.session.run(None, inputs)[0]
            if logits.shape not in ((len(batch),), (len(batch), 1)) or not np.isfinite(logits).all():
                raise ValueError("Expected one finite relevance logit per pair")
            result.extend(float(logit) for logit in logits.flat)
        return result


def metrics(rows, threshold):
    """AUC counts all cross-label orderings; paired_score keeps each matched contrast."""
    positives = [score for label, score in rows if label]
    negatives = [score for label, score in rows if not label]
    orderings = [(a > b) + .5 * (a == b) for a in positives for b in negatives]
    return {
        "kept": sum(score >= threshold for score in positives),
        "positives": len(positives),
        "false": sum(score >= threshold for score in negatives),
        "negatives": len(negatives),
        "auc": sum(orderings) / len(orderings) if orderings else None,
    }


def paired_score(rows):
    """Compare positive and negative for each fixture row, in fixture order."""
    if len(rows) % 2 or any(a[0] is not True or b[0] is not False
                            for a, b in zip(rows[::2], rows[1::2])):
        raise ValueError("Expected successive positive/negative paired contrasts")
    outcomes = [a[1] - b[1] for a, b in zip(rows[::2], rows[1::2])]
    return sum(x > 0 for x in outcomes), sum(x == 0 for x in outcomes), len(outcomes)


def evaluate(reranker, encoder, split, threshold):
    pairs = list(old_pairs(encoder) if split == "fixed" else blind_pairs())
    if split == "holdout":
        encoder.warm(t for _, _, q, f in pairs for t in (q, f))
    print(f"{split}: {len(pairs)} pairs")
    if reranker is None:
        scores = [None] * len(pairs)
    else:
        start = time.perf_counter()
        scores = reranker.scores([(q, f) for _, _, q, f in pairs])
        elapsed_ms = 1000 * (time.perf_counter() - start) / len(pairs)
        print(f"reranker end-to-end average {elapsed_ms:.1f} ms/pair")
    groups = defaultdict(lambda: defaultdict(list))
    for (group, label, question, fact), score in zip(pairs, scores, strict=True):
        baseline = float(encoder.cache[question] @ encoder.cache[fact])
        groups[group]["cosine"].append((label, baseline))
        if score is not None:
            groups[group]["reranker"].append((label, score))
    for group, models in groups.items():
        for name, rows in models.items():
            cutoff = .55 if name == "cosine" else threshold
            print(group, name, f"cutoff={cutoff:g}", metrics(rows, cutoff))
            if group != "unrelated":
                wins, ties, total = paired_score(rows)
                print(f"paired ordering: {wins}/{total} strict wins, {ties} ties")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path)
    parser.add_argument("--tokenizer", type=Path)
    parser.add_argument("--baseline-only", action="store_true",
                        help="Evaluate the existing BGE assets without a cross-encoder")
    parser.add_argument("--split", choices=("fixed", "holdout", "both"), default="both")
    parser.add_argument("--threshold", type=float, default=0.0,
                        help="Fixed relevance logit cutoff, chosen before reading holdout scores")
    args = parser.parse_args()
    if not math.isfinite(args.threshold):
        parser.error("--threshold must be finite")
    if args.baseline_only:
        if args.model or args.tokenizer:
            parser.error("--baseline-only does not accept model or tokenizer paths")
        reranker = None
    else:
        if not args.model or not args.tokenizer:
            parser.error("Supply --model and --tokenizer, or use --baseline-only")
        reranker = Reranker(args.model, args.tokenizer)
    encoder = Encoder()
    for split in ("fixed", "holdout") if args.split == "both" else (args.split,):
        evaluate(reranker, encoder, split, args.threshold)
