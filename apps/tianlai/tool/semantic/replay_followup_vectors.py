"""Export authentic BGE vectors for the synthetic AgentRuntime follow-up replay.

Usage: python tool/semantic/replay_followup_vectors.py <output.json>
On Windows set ORT_LIB to an existing VC++ runtime directory when needed.
"""
import argparse
import json
import os
from pathlib import Path

if os.name == "nt" and os.environ.get("ORT_LIB"):
    runtime = os.add_dll_directory(os.environ["ORT_LIB"])

from evaluate_memory_support import Encoder


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--fixture", type=Path, default=Path(__file__).with_name("followup_cases.json"))
    args = parser.parse_args()
    cases = json.loads(args.fixture.read_text(encoding="utf8"))
    texts = [row[key] for row in cases for key in ("fact", "decoy")]
    for row in cases:
        for query, clue in (("question", "clue"), ("absent", "absentClue")):
            q, c = row[query], row[clue]
            texts.extend((q, c, f"{q}\n{c}"))
    encoder = Encoder()
    encoder.warm(texts)
    vectors = {text: vector.tolist() for text, vector in encoder.cache.items()}
    args.output.write_text(
        json.dumps(vectors, ensure_ascii=False, allow_nan=False), encoding="utf8",
    )
    print(f"{len(cases)} cases, {len(vectors)} BGE vectors in {args.output}")


if __name__ == "__main__":
    main()
