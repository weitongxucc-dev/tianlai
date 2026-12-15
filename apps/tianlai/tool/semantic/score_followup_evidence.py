"""Score synthetic two-turn question/passage pairs with the local Preview 43 model.

Usage: python tool/semantic/score_followup_evidence.py MODEL TOKENIZER OUTPUT
On Windows set ORT_LIB when the VC++ runtime requires a process-local path.
"""
import argparse
import json
import os
from pathlib import Path
from time import perf_counter

if os.name == "nt" and os.environ.get("ORT_LIB"):
    runtime = os.add_dll_directory(os.environ["ORT_LIB"])

from evaluate_reranker import Reranker
from evaluate_top_five import verify


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("model", "tokenizer", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--fixture", type=Path, default=Path(__file__).with_name("followup_cases.json"))
    args = parser.parse_args()
    verify(args.model, "6c2513767fb63d008a4377bef7a7a3555433d9436342bb53e35a3a72ffc52d4b")
    verify(args.tokenizer, "62c24cdc13d4c9952d63718d6c9fa4c287974249e16b7ade6d5a85e7bbb75626")

    cases = json.loads(args.fixture.read_text(encoding="utf8"))
    docs = [row[field] for row in cases for field in ("fact", "decoy")]
    queries = list(dict.fromkeys(
        text for row in cases
        for question, clue in (("question", "clue"), ("absent", "absentClue"))
        for text in (row[question], f"{row[question]}\n{row[clue]}")
    ))
    pairs = [(query, doc) for query in queries for doc in docs]
    reranker = Reranker(args.model, args.tokenizer)
    start = perf_counter()
    output = {query: {} for query in queries}
    for (query, doc), score in zip(pairs, reranker.scores(pairs), strict=True):
        output[query][doc] = score
    args.output.write_text(
        json.dumps(output, ensure_ascii=False, allow_nan=False), encoding="utf8",
    )
    print(f"{len(pairs)} MiniLM pair scores in {perf_counter() - start:.1f}s")


if __name__ == "__main__":
    main()
