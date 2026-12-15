"""Preview 50 paired synthetic holdout with the frozen Preview 49 evaluator.

Check offline:
    python tool/semantic/run_extractive_blind50.py check

Online (explicit opt-in, run by the operator with a configured key):
    python tool/semantic/run_extractive_blind50.py live
"""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path

import evaluate_extractive_evidence as scorer
import run_extractive_deepseek as baseline

FIXTURE = Path(__file__).with_name("extractive_blind50.json")


def load_cases():
    facts = json.loads(FIXTURE.read_text(encoding="utf8"))
    rows, categories, examples = [], {}, {}
    for i, row in enumerate(facts):
        body = row["context"]
        source_id = f"blind50-{i:02}"
        gold = set()
        for quote in row["answers"]:
            if not quote.strip() or body.count(quote) != 1:
                raise ValueError(f"{source_id}: label must occur once in the original")
            start = scorer.utf16_length(body[:body.index(quote)])
            gold.add((start, start + scorer.utf16_length(quote)))
        if not gold or row["question"] == row["absent"]:
            raise ValueError(f"{source_id}: invalid positive/negative pair")
        categories[i] = row["category"]
        examples[i] = row["answers"][0]
        for question, spans in ((row["question"], gold), (row["absent"], ())):
            case_id = hashlib.sha256(f"{source_id}\n{question}".encode()).hexdigest()[:16]
            rows.append(scorer.Case(case_id, source_id, question, body, frozenset(spans), i))
    if len({row.id for row in rows}) != len(rows):
        raise ValueError("Duplicate case id")
    return sorted(rows, key=lambda row: row.id), categories, examples


def batches(rows):
    # Keep paired questions apart, as in Preview 49.
    groups = [[], []]
    seen = set()
    for row in rows:
        groups[int(row.source_id in seen)].append(row)
        seen.add(row.source_id)
    for group in groups:
        for start in range(0, len(group), 10):
            yield group[start:start + 10]


def model_items(batch):
    return [{"sourceId": row.source_id, "context": row.context, "question": row.question}
            for row in batch]


def report(rows, categories, predictions):
    overall = scorer.evaluate(rows, predictions)
    by_category = {}
    by_id = {row["id"]: row for row in predictions}
    for category in dict.fromkeys(categories.values()):
        selected = [row for row in rows if categories[row.pair] == category]
        by_category[category] = scorer.evaluate(selected, [by_id[row.id] for row in selected])
    return {
        "overall": overall,
        "by_category": by_category,
        "sha256": {
            "fixture": hashlib.sha256(FIXTURE.read_text(encoding="utf8").encode()).hexdigest(),
            "query_predict": hashlib.sha256(
                Path(baseline.__file__).read_text(encoding="utf8").encode()).hexdigest(),
            "scorer": hashlib.sha256(
                Path(scorer.__file__).read_text(encoding="utf8").encode()).hexdigest(),
        },
    }


def offline_check(rows, categories, examples):
    if Counter(categories.values()) != Counter({
        "multi_sentence": 4, "timeline": 4, "correction": 4,
        "same_name": 4, "missing_attribute": 4,
    }):
        raise ValueError("Expected 4 pairs for each category")
    for batch in batches(rows):
        items = model_items(batch)
        if len({item["sourceId"] for item in items}) != len(items):
            raise ValueError("A batch contains both questions for one source")
    # Exercise the unchanged adapter and scorer with an oracle and with the
    # same literal positive quote reused on the negative question.
    good = [
        baseline.predict(row, {
            "sourceId": row.source_id, "quote": examples[row.pair] if row.gold else None,
        })
        for row in rows
    ]
    borrowed = [
        baseline.predict(row, {"sourceId": row.source_id, "quote": examples[row.pair]})
        for row in rows
    ]
    good_report = report(rows, categories, good)
    borrowed_report = scorer.evaluate(rows, borrowed)
    if good_report["overall"]["paired_pass"] != len(categories):
        raise ValueError("Labeled oracle did not pass")
    if borrowed_report["missing_attribute"].get("wrong_span") != len(categories):
        raise ValueError("Borrowed same-source quotes must fail on every negative")
    return {
        "synthetic_control": good_report,
        "positive_quote_reused_on_negative": borrowed_report["missing_attribute"],
    }


def live(rows, categories):
    secret = os.environ.get("DEEPSEEK_API_KEY")
    if not secret or os.environ.get("TIANLAI_LIVE_DEEPSEEK") != "1":
        raise SystemExit("Online synthetic evaluation requires explicit opt-in")
    predictions = []
    for batch in batches(rows):
        predictions.extend(
            baseline.predict(row, answer)
            for row, answer in zip(batch, baseline.query(secret, model_items(batch)), strict=True)
        )
    return report(rows, categories, predictions)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("check", "live"))
    args = parser.parse_args()
    rows, categories, examples = load_cases()
    output = offline_check(rows, categories, examples) if args.mode == "check" else live(rows, categories)
    print(json.dumps(output, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
