from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from evaluate_extractive_evidence import Case, cases, evaluate, outcome
from run_extractive_onnx import choose_span, run


class EvidenceEvaluationTest(unittest.TestCase):
    def setUp(self):
        self.rows = list(cases())

    def test_inputs_expose_no_labels_and_paired_oracle_passes(self):
        self.assertEqual(len(self.rows), 40)
        self.assertEqual(len({row.source_id for row in self.rows}), 20)
        self.assertEqual(set(self.rows[0].model_input()), {"id", "sourceId", "question", "context"})
        predictions = []
        for row in self.rows:
            if row.gold:
                start, end = min(row.gold)
                quote = row.context.encode("utf-16-le")[start * 2:end * 2].decode("utf-16-le")
                predictions.append({"id": row.id, "decision": "answer", "sourceId": row.source_id,
                                    "start": start, "end": end, "quote": quote})
            else:
                predictions.append({"id": row.id, "decision": "abstain"})
        report = evaluate(self.rows, predictions)
        self.assertEqual(report["answerable"]["correct"], 20)
        self.assertEqual(report["missing_attribute"]["abstained"], 20)
        self.assertEqual(report["paired_pass"], 20)

    def test_same_literal_answer_is_wrong_for_the_missing_attribute_question(self):
        good, absent = self.rows[:2]
        start, end = min(good.gold)
        prediction = {"id": good.id, "decision": "answer", "sourceId": good.source_id,
                      "start": start, "end": end, "quote": good.context[start:end]}
        self.assertEqual(outcome(good, prediction), "correct")
        self.assertEqual(outcome(absent, {**prediction, "id": absent.id}), "wrong_span")
        self.assertEqual(outcome(good, {**prediction, "quote": "另外一天"}), "invalid")
        self.assertEqual(outcome(good, {**prediction, "sourceId": "other"}), "invalid")

    def test_missing_or_duplicate_predictions_cannot_change_denominators(self):
        output = [{"id": row.id, "decision": "abstain"} for row in self.rows]
        self.assertEqual(evaluate(self.rows, output)["paired_pass"], 0)
        with self.assertRaisesRegex(ValueError, "Missing 1"):
            evaluate(self.rows, output[:-1])
        with self.assertRaisesRegex(ValueError, "Duplicate or unknown"):
            evaluate(self.rows, [*output, output[-1]])

    def test_span_adapter_excludes_question_tokens_and_respects_the_rejection_score(self):
        # Synthetic logits test offsets and rejection only.
        case = Case("x", "s", "电影几点", "🎵三点", frozenset({(2, 4)}), 1)
        row = case.model_input()
        offsets, ids = [(0, 0), (0, 2), (0, 1), (1, 3)], [None, 0, 1, 1]
        pred = choose_span(row, offsets, ids, [0, 100, -1, 4], [0, 100, -1, 4])
        self.assertEqual(pred["quote"], "三点")
        self.assertEqual(outcome(case, pred), "correct")
        self.assertEqual(choose_span(row, offsets, ids, [6, 100, 0, 4], [6, 100, 0, 4]),
                         {"id": "x", "decision": "abstain"})

    def test_onnx_adapter_loads_two_outputs_and_binds_the_returned_span(self):
        # This graph exercises the model I/O contract via actual ONNX Runtime.
        import onnx
        from onnx import TensorProto, helper
        from tokenizers import Tokenizer, models, pre_tokenizers, processors
        tokens = ("[PAD]", "[UNK]", "[CLS]", "[SEP]", "fact", "query")
        tokenizer = Tokenizer(models.WordPiece(vocab={t: i for i, t in enumerate(tokens)},
                                              unk_token="[UNK]"))
        tokenizer.pre_tokenizer = pre_tokenizers.Whitespace()
        tokenizer.post_processor = processors.TemplateProcessing(
            single="[CLS] $A [SEP]", pair="[CLS] $A [SEP] $B:1 [SEP]:1",
            special_tokens=[("[CLS]", 2), ("[SEP]", 3)],
        )
        graph = helper.make_graph(
            [helper.make_node("Cast", ["input_ids"], [name], to=TensorProto.FLOAT)
             for name in ("start_logits", "end_logits")],
            "transport_test",
            [helper.make_tensor_value_info(name, TensorProto.INT64, [1, "length"])
             for name in ("input_ids", "attention_mask")],
            [helper.make_tensor_value_info(name, TensorProto.FLOAT, [1, "length"])
             for name in ("start_logits", "end_logits")],
        )
        graph_model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)], ir_version=8)
        with TemporaryDirectory() as folder:
            model, vocab = Path(folder) / "tiny.onnx", Path(folder) / "tokenizer.json"
            onnx.save_model(graph_model, model)
            tokenizer.save(str(vocab))
            row = Case("x", "source", "query", "🎵 fact", frozenset({(3, 7)}), 1)
            (prediction,) = run(model, vocab, [row.model_input()], 32)
            self.assertEqual(outcome(row, prediction), "correct")


if __name__ == "__main__":
    unittest.main()
