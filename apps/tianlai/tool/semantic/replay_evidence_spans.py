"""Replay the local MiniLM relevance model on unchanged synthetic holdout pairs.

MiniLM produces only a score. The replay harness attaches the exact supplied
passage as the candidate quote, to measure what a literal check can establish
even when the quote has no transcription errors.
"""
import argparse
import json
import os
from pathlib import Path

if os.name == "nt" and os.environ.get("ORT_LIB"):
    runtime = os.add_dll_directory(os.environ["ORT_LIB"])

from evaluate_memory_support import blind_pairs
from evaluate_reranker import Reranker
from evaluate_top_five import verify


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("model", "tokenizer", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    verify(args.model, "6c2513767fb63d008a4377bef7a7a3555433d9436342bb53e35a3a72ffc52d4b")
    verify(args.tokenizer, "62c24cdc13d4c9952d63718d6c9fa4c287974249e16b7ade6d5a85e7bbb75626")
    rows = list(blind_pairs())
    scores = Reranker(args.model, args.tokenizer).scores([(q, fact) for _, _, q, fact in rows])
    replay = []
    for i, ((_, _, question, fact), score) in enumerate(zip(rows, scores, strict=True)):
        replay.append({
            "question": question,
            "score": score,
            "claim": {
                "requestId": f"request-{i}",
                "sourceId": f"source-{i // 2}",
                "revision": 1,
                "parentRevision": None,
                "start": 0,
                "end": len(fact.encode("utf-16-le")) // 2,
                "quote": fact,
                "conclusion": "supports" if score >= 0 else "insufficient",
            },
        })
    args.output.write_text(json.dumps(replay, ensure_ascii=False, allow_nan=False), encoding="utf8")
    print(f"{len(replay)} MiniLM scores with supplied source spans")


if __name__ == "__main__":
    main()
