"""Run only the pinned synthetic fixture through the generated Android assets."""
import argparse
import ast
import json
from pathlib import Path
import re
import time

import numpy as np
import onnxruntime as ort
from tokenizers import BertWordPieceTokenizer

APP = Path(__file__).resolve().parents[2]
ASSETS = APP / "android/app/src/uitest/assets/semantic"


def fixture():
    text = (APP / "test/fixtures/memory_paraphrases.dart").read_text(encoding="utf8")
    pairs = [ast.literal_eval(s) for s in re.findall(r"^\s*(\('.*'\)),\s*$", text, re.M)]
    def strings(name):
        raw = text.split("const " + name + " = ", 1)[1].split(";", 1)[0]
        return ast.literal_eval(raw)
    docs = [row[0] for row in pairs] + strings("memoryDistractors")
    questions = [(row[k], i, group) for k, group in [(1, "direct"), (2, "rewrite")]
                 for i, row in enumerate(pairs)]
    questions += [(q, -1, "unrelated") for q in strings("unrelatedQuestions")]
    assert len(pairs) == 100 and len(questions) == 220 and len(docs) == 140
    return docs, questions


def evaluate(output):
    docs, questions = fixture()
    tokenizer = BertWordPieceTokenizer(str(ASSETS / "vocab.txt"), lowercase=False)
    tokenizer.enable_truncation(128)
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    session = ort.InferenceSession(str(ASSETS / "bge.onnx"), options, providers=["CPUExecutionProvider"])

    def encode(text):
        ids = np.asarray([tokenizer.encode(text).ids], dtype=np.int64)
        vector = session.run(["embeddings"], {
            "input_ids": ids, "attention_mask": np.ones_like(ids), "token_type_ids": np.zeros_like(ids)
        })[0][0]
        assert vector.shape == (512,) and abs(np.linalg.norm(vector) - 1) < 1e-5
        return vector

    start = time.perf_counter()
    vectors = np.stack([encode(doc) for doc in docs])
    queries = []
    for question, expected, group in questions:
        scores = vectors @ encode(question)
        top = [[int(i), float(scores[i])] for i in np.argsort(-scores, kind="stable")[:6]]
        queries.append(dict(query=question, expected=expected, group=group, top=top))
    print("Elapsed seconds", time.perf_counter() - start)
    output.write_text(json.dumps(dict(docs=docs, queries=queries), ensure_ascii=False,
                                 allow_nan=False), encoding="utf8")
    for group in ("direct", "rewrite", "unrelated"):
        rows = [row for row in queries if row["group"] == group]
        print(group, len(rows), "top1 cosine min/median/max",
              np.percentile([r["top"][0][1] for r in rows], [0, 50, 100]))
        if group != "unrelated":
            for k in (1, 5):
                print("top", k, sum(any(i == r["expected"] for i, _ in r["top"][:k]) for r in rows))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    evaluate(parser.parse_args().output)
