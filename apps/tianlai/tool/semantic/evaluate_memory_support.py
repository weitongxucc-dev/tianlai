"""Offline comparison of whole-sentence similarity and passage coverage."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re

import numpy as np
import onnxruntime as ort
from tokenizers import BertWordPieceTokenizer

from evaluate_bge import APP, ASSETS, fixture

SPAN_BOUNDARY = re.compile(r"[\s，,。！？!?；;：:、]+")
UNITS = re.compile(r"[A-Za-z0-9]+|[^\s]")
P_MIN = 6
MIN_SIMILARITY = .55
COVERAGE_WEIGHT = .25


def passages(text):
    text = text.strip()
    parts = [s for s in SPAN_BOUNDARY.split(text) if len(UNITS.findall(s)) >= P_MIN]
    units = list(UNITS.finditer(text))
    if len(parts) >= 2:
        return [text, parts[0], parts[-1]]
    if len(units) < 12:
        return [text]
    split_left = units[(len(units) * 3 - 1) // 5].end()
    split_right = units[len(units) * 2 // 5].start()
    return [text, text[:split_left], text[split_right:]]


class Encoder:
    def __init__(self):
        self.tokenizer = BertWordPieceTokenizer(str(ASSETS / "vocab.txt"), lowercase=False)
        self.tokenizer.enable_truncation(128)
        self.tokenizer.enable_padding(pad_id=0, pad_token="[PAD]")
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 2
        self.session = ort.InferenceSession(str(ASSETS / "bge.onnx"), opts, providers=["CPUExecutionProvider"])
        self.cache = {}

    def warm(self, texts):
        pending = list(dict.fromkeys(t for t in texts if t not in self.cache))
        for start in range(0, len(pending), 16):
            batch = pending[start:start + 16]
            tokens = self.tokenizer.encode_batch(batch)
            ids = np.asarray([t.ids for t in tokens], dtype=np.int64)
            mask = np.asarray([t.attention_mask for t in tokens], dtype=np.int64)
            vectors = self.session.run(["embeddings"], {
                "input_ids": ids, "attention_mask": mask, "token_type_ids": np.zeros_like(ids)
            })[0]
            self.cache.update(zip(batch, vectors))

    def comparisons(self, question, fact):
        q = np.stack([self.cache[t] for t in passages(question)])
        f = np.stack([self.cache[t] for t in passages(fact)])
        scores = q @ f.T
        base = float(scores[0, 0])
        coverage = float(np.min(np.max(scores[1:, :], axis=1))) if len(q) > 1 else base
        return base, coverage


def old_pairs(encoder):
    docs, qs = fixture()
    encoder.warm(t for s in docs + [q for q, _, _ in qs] for t in passages(s))
    documents = np.stack([encoder.cache[d] for d in docs])
    for question, expected, group in qs:
        indices = np.argsort(-(documents @ encoder.cache[question]), kind="stable")
        if expected >= 0:
            yield group, True, question, docs[expected]
        wrong = next(i for i in indices if i != expected)
        yield group, False, question, docs[wrong]


def blind_pairs():
    rows = json.loads((APP / "test/fixtures/semantic_holdout.json").read_text(encoding="utf8"))
    for row in rows:
        yield "holdout", True, row["question"], row["fact"]
        yield "holdout", False, row["absent"], row["fact"]


def evaluate(encoder, pairs, *, replay=None):
    pairs = list(pairs)
    encoder.warm(t for _, _, q, f in pairs for s in (q, f) for t in passages(s))
    groups = defaultdict(list)
    for group, label, question, fact in pairs:
        groups[group].append((label, *encoder.comparisons(question, fact)))
    for group, rows in groups.items():
        print(group, "positive", sum(row[0] for row in rows), "negative", sum(not row[0] for row in rows))
        for blend in (0, COVERAGE_WEIGHT):
            good, wrong = [sum(label == side and base >= MIN_SIMILARITY
                               and (1-blend)*base + blend*cover >= MIN_SIMILARITY
                               for label, base, cover in rows) for side in (True, False)]
            print(f"weight={blend:.2f} threshold={MIN_SIMILARITY:.2f} correct={good} wrong={wrong}")
    if replay:
        replay.write_text(json.dumps({
            "pairs": [
                [group, label, question, fact, base >= MIN_SIMILARITY
                 and (1-COVERAGE_WEIGHT)*base + COVERAGE_WEIGHT*cover >= MIN_SIMILARITY]
                for group, label, question, fact in pairs
                for base, cover in [encoder.comparisons(question, fact)]
            ],
            "vectors": {t: v.tolist() for t, v in encoder.cache.items()},
        }, ensure_ascii=False, allow_nan=False), encoding="utf8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--holdout", action="store_true")
    parser.add_argument("--replay", type=Path)
    args = parser.parse_args()
    encoder = Encoder()
    evaluate(encoder, blind_pairs() if args.holdout else old_pairs(encoder), replay=args.replay)
