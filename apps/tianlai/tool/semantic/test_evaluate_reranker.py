"""Local checks for the evaluator; the tiny ONNX graph exercises I/O only."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np
import onnx
from onnx import TensorProto, helper
from tokenizers import Tokenizer, models, pre_tokenizers, processors

from evaluate_reranker import Reranker, metrics, paired_score


class RerankerTest(unittest.TestCase):
    def test_scores_use_question_and_passage_with_padding_and_batching(self):
        vocab = {word: i for i, word in enumerate(
            ("[PAD]", "[UNK]", "[CLS]", "[SEP]", "query", "fact", "extra")
        )}
        tokenizer = Tokenizer(models.WordPiece(vocab=vocab, unk_token="[UNK]"))
        tokenizer.pre_tokenizer = pre_tokenizers.Whitespace()
        tokenizer.post_processor = processors.TemplateProcessing(
            single="[CLS] $A [SEP]", pair="[CLS] $A [SEP] $B:1 [SEP]:1",
            special_tokens=[("[CLS]", 2), ("[SEP]", 3)],
        )
        inputs = [
            helper.make_tensor_value_info(name, TensorProto.INT64, ["batch", "length"])
            for name in ("input_ids", "attention_mask", "token_type_ids")
        ]
        output = helper.make_tensor_value_info("logits", TensorProto.FLOAT, ["batch", 1])
        graph = helper.make_graph(
            [
                helper.make_node("Add", ["input_ids", "token_type_ids"], ["with_types"]),
                helper.make_node("Mul", ["with_types", "attention_mask"], ["masked"]),
                helper.make_node("ReduceSum", ["masked"], ["sum"], axes=[1]),
                helper.make_node("Cast", ["sum"], ["logits"], to=TensorProto.FLOAT),
            ],
            "smoke", inputs, [output],
        )
        model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 11)], ir_version=8)
        onnx.checker.check_model(model)
        with TemporaryDirectory() as folder:
            tok_path, model_path = (Path(folder) / name for name in ("tokenizer.json", "model.onnx"))
            tokenizer.save(str(tok_path))
            onnx.save_model(model, str(model_path))
            reranker = Reranker(model_path, tok_path)
            pairs = [("query", "fact"), ("extra", "fact extra")] * 9
            np.testing.assert_array_equal(reranker.scores(pairs), [19.0, 28.0] * 9)

    def test_reports_precision_tradeoff_and_ties(self):
        rows = [(True, 1.0), (False, -1.0), (True, 0.0), (False, 0.0)]
        self.assertEqual(metrics(rows, 0.0), {
            "kept": 2, "positives": 2, "false": 1, "negatives": 2, "auc": .875,
        })
        self.assertEqual(paired_score(rows), (1, 1, 2))
        self.assertIsNone(metrics([(False, 0.0)], 0.0)["auc"])
        with self.assertRaises(ValueError):
            paired_score([(True, .2)])


if __name__ == "__main__":
    unittest.main()
