"""Score an extractive QA model with positive and missing-attribute pairs.

python tool/semantic/evaluate_extractive_evidence.py prepare INPUTS.jsonl
python tool/semantic/evaluate_extractive_evidence.py score PREDICTIONS.jsonl

Prepare omits gold answers and answerability labels. Pass each input's question
and context to a model, then emit exactly one record per id:
    {"id":"...", "decision":"abstain"}
or:
    {"id":"...", "decision":"answer", "sourceId":"...", "start":0, "end":2, "quote":"原文"}
Offsets are UTF-16 code units, end-exclusive, in the unmodified context.
A prediction gets credit for the required attribute only at a labeled span.
A genuine quote at a different position is still a wrong answer.
"""
import argparse
from collections import Counter
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "test/fixtures/semantic_holdout.json"
ANNOTATIONS = Path(__file__).with_name("extractive_holdout_answers.json")


def utf16_length(text):
    return len(text.encode("utf-16-le")) // 2


@dataclass(frozen=True)
class Case:
    id: str
    source_id: str
    question: str
    context: str
    gold: frozenset[tuple[int, int]]
    pair: int

    def model_input(self):
        return {
            "id": self.id, "sourceId": self.source_id,
            "question": self.question, "context": self.context,
        }


def cases():
    texts = json.loads(FIXTURE.read_text(encoding="utf8"))
    annotations = json.loads(ANNOTATIONS.read_text(encoding="utf8"))
    for i, (row, answers) in enumerate(zip(texts, annotations, strict=True)):
        context = row["fact"]
        spans = set()
        for piece in answers:
            if not piece or context.count(piece) != 1:
                raise ValueError(f"Expected a single gold occurrence: {i}, {piece!r}")
            start = utf16_length(context[:context.index(piece)])
            spans.add((start, start + utf16_length(piece)))
        if not spans:
            raise ValueError(f"Missing positive labels for pair {i}")
        source_id = f"source-{i:02}"
        for field, gold in (("question", spans), ("absent", ())):
            question = row[field]
            digest = hashlib.sha256(f"{source_id}\n{question}".encode()).hexdigest()[:16]
            yield Case(digest, source_id, question, context, frozenset(gold), i)


def outcome(case, prediction):
    decision = prediction.get("decision")
    if decision == "abstain":
        return "abstained" if prediction.keys() == {"id", "decision"} else "invalid"
    if decision != "answer" or prediction.get("sourceId") != case.source_id:
        return "invalid"
    start, end, quote = (prediction.get(field) for field in ("start", "end", "quote"))
    body = case.context.encode("utf-16-le")
    if (type(start) is not int or type(end) is not int or
            not 0 <= start < end <= len(body) // 2 or
            not isinstance(quote, str) or not quote.strip()):
        return "invalid"
    try:
        original = body[2 * start:2 * end].decode("utf-16-le")
    except UnicodeDecodeError:
        return "invalid"
    if quote != original:
        return "invalid"
    return "correct" if (start, end) in case.gold else "wrong_span"


def evaluate(rows, predictions):
    rows = {row.id: row for row in rows}
    by_id = {}
    for pred in predictions:
        if not isinstance(pred, dict) or not isinstance(pred.get("id"), str):
            raise ValueError("Each prediction needs a string id")
        key = pred["id"]
        if key in by_id or key not in rows:
            raise ValueError(f"Duplicate or unknown prediction id: {key}")
        by_id[key] = pred
    missing = rows.keys() - by_id.keys()
    if missing:
        raise ValueError(f"Missing {len(missing)} prediction rows")

    groups = {"answerable": Counter(), "missing_attribute": Counter()}
    paired = {}
    for key, row in rows.items():
        verdict = outcome(row, by_id[key])
        group = "answerable" if row.gold else "missing_attribute"
        groups[group][verdict] += 1
        paired.setdefault(row.pair, {})[group] = verdict
    return {
        **{group: {"total": sum(result.values()), **dict(result)}
           for group, result in groups.items()},
        "paired_pass": sum(
            pair.get("answerable") == "correct" and pair.get("missing_attribute") == "abstained"
            for pair in paired.values()
        ),
        "pairs": len(paired),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "score"))
    parser.add_argument("file", type=Path)
    args = parser.parse_args()
    rows = sorted(cases(), key=lambda item: item.id)
    if args.command == "prepare":
        with args.file.open("w", encoding="utf8", newline="\n") as output:
            for row in rows:
                print(json.dumps(row.model_input(), ensure_ascii=False), file=output)
    else:
        with args.file.open(encoding="utf8") as stream:
            try:
                report = evaluate(rows, (json.loads(line) for line in stream if line.strip()))
            except ValueError as error:
                parser.error(str(error))
        print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
