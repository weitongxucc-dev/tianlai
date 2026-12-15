"""Encode the synthetic mixed library for the Dart local-retrieval replay.

python tool/semantic/replay_mixed_memory51.py OUTPUT.json
On Windows set ORT_LIB when ONNX Runtime needs a process-local DLL directory.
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
    args = parser.parse_args()
    corpus = json.loads(Path(__file__).with_name("mixed_memory51.json").read_text(encoding="utf8"))
    texts = [row["text"] for row in corpus["docs"] + corpus["questions"]]
    encoder = Encoder()
    encoder.warm(texts)
    args.output.write_text(json.dumps({text: vector.tolist() for text, vector in encoder.cache.items()},
                                      ensure_ascii=False, allow_nan=False), encoding="utf8")
    print(f"{len(encoder.cache)} local BGE vectors")


if __name__ == "__main__":
    main()
