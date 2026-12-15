"""Replay two local models over the fixed and independent synthetic fixtures.

BGE retrieves exactly five candidates. Equal-weight reciprocal rank fusion
with k=5 orders those same candidates using BGE and MiniLM ranks. The original
thresholds from the earlier experiments are used for a separate answerability
simulation. They are fixed before evaluating either fixture.
"""
import argparse
from collections import defaultdict
from dataclasses import dataclass
import hashlib
from pathlib import Path
from time import perf_counter

import numpy as np

from evaluate_memory_support import Encoder, blind_pairs, fixture
from evaluate_reranker import Reranker

CANDIDATE_LIMIT = 5
RANK_OFFSET = 5
COSINE_CUTOFF = .55
LOGIT_CUTOFF = 0.0


@dataclass(frozen=True)
class Query:
    text: str
    group: str
    expected: int | None
    near: int | None = None


@dataclass(frozen=True)
class Candidate:
    index: int
    cosine: float
    logit: float


def rerank(candidates):
    """Stable on fusion ties, with the input order already sorted by BGE."""
    mini_order = sorted(candidates, key=lambda item: -item.logit)
    mini_rank = {item.index: rank for rank, item in enumerate(mini_order, 1)}
    original_rank = {item.index: rank for rank, item in enumerate(candidates, 1)}
    return sorted(candidates, key=lambda item: -(
        1 / (RANK_OFFSET + original_rank[item.index])
        + 1 / (RANK_OFFSET + mini_rank[item.index])
    ))


@dataclass
class Counts:
    answerable: int = 0
    unanswerable: int = 0
    first: int = 0
    in_five: int = 0
    accepted_correct: int = 0
    accepted_wrong: int = 0
    accepted_no_answer: int = 0
    known_near_first: int = 0

    def add(self, query, ordered, *, require_cross_encoder):
        first = ordered[0]
        passes = first.cosine >= COSINE_CUTOFF and (
            not require_cross_encoder or first.logit >= LOGIT_CUTOFF
        )
        if query.expected is None:
            self.unanswerable += 1
            self.accepted_no_answer += int(passes)
            self.known_near_first += int(first.index == query.near)
        else:
            self.answerable += 1
            self.first += int(first.index == query.expected)
            self.in_five += int(any(item.index == query.expected for item in ordered))
            self.accepted_correct += int(passes and first.index == query.expected)
            self.accepted_wrong += int(passes and first.index != query.expected)


def evaluate(encoder, reranker, docs, queries):
    encoder.warm([*docs, *(query.text for query in queries)])
    vectors = np.stack([encoder.cache[document] for document in docs])
    full_scores = [vectors @ encoder.cache[query.text] for query in queries]
    retrieved = [np.argsort(-scores, kind="stable")[:CANDIDATE_LIMIT] for scores in full_scores]
    pairs = [(query.text, docs[i]) for query, indices in zip(queries, retrieved)
             for i in indices]
    start = perf_counter()
    logits = iter(reranker.scores(pairs))
    print(f"{len(queries)} questions, {len(pairs)} pairs, "
          f"rerank stage {(perf_counter() - start) * 1000 / len(queries):.1f} ms/question")
    results = defaultdict(lambda: (Counts(), Counts(), Counts()))
    for query, indices, scores in zip(queries, retrieved, full_scores, strict=True):
        original = [Candidate(int(i), float(scores[i]), next(logits)) for i in indices]
        fused = rerank(original)
        baseline, agreement, combined = results[query.group]
        baseline.add(query, original, require_cross_encoder=False)
        agreement.add(query, original, require_cross_encoder=True)
        combined.add(query, fused, require_cross_encoder=True)
    for group, (baseline, agreement, combined) in results.items():
        if baseline.in_five != combined.in_five:
            raise AssertionError("The display candidates must be preserved")
        for mode, c in zip(("BGE", "BGE order + both cutoffs", "fused + both cutoffs"),
                           (baseline, agreement, combined), strict=True):
            print(group, mode,
                  f"first={c.first}/{c.answerable} five={c.in_five}/{c.answerable}",
                  f"accepted_correct={c.accepted_correct}/{c.answerable}",
                  f"accepted_wrong={c.accepted_wrong}/{c.answerable}",
                  f"accepted_no_answer={c.accepted_no_answer}/{c.unanswerable}",
                  f"known_near_first={c.known_near_first}/{c.unanswerable}")
    return dict(results)


def fixtures():
    docs, rows = fixture()
    yield "fixed", docs, [Query(q, group, None if i == -1 else i) for q, i, group in rows]
    holdout_pairs = list(blind_pairs())
    holdout_docs = [fact for _, is_positive, _, fact in holdout_pairs if is_positive]
    all_docs = holdout_docs + docs
    index_for = {fact: i for i, fact in reversed(list(enumerate(all_docs)))}
    yield "holdout", all_docs, [
        Query(question, "holdout_positive" if yes else "holdout_absent",
              index_for[fact] if yes else None, None if yes else index_for[fact])
        for _, yes, question, fact in holdout_pairs
    ]


def verify(path, expected):
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
            raise ValueError(f"Expected the verified Preview 43 artifact at {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--tokenizer", type=Path, required=True)
    args = parser.parse_args()
    verify(args.model, "6c2513767fb63d008a4377bef7a7a3555433d9436342bb53e35a3a72ffc52d4b")
    verify(args.tokenizer, "62c24cdc13d4c9952d63718d6c9fa4c287974249e16b7ade6d5a85e7bbb75626")

    encoder = Encoder()
    reranker = Reranker(args.model, args.tokenizer)
    for label, documents, queries in fixtures():
        print(f"{label}: {len(documents)} documents")
        evaluate(encoder, reranker, documents, queries)


if __name__ == "__main__":
    main()
