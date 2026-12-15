"""Test rank fusion, stable display, and distinct lead/answer measurements."""
import unittest

from evaluate_top_five import Candidate, Counts, Query, rerank


class TopFiveTest(unittest.TestCase):
    def test_cross_encoder_promotes_candidates_without_changing_membership(self):
        original = [
            Candidate(0, .80, -2),
            Candidate(1, .70, 4),
            Candidate(2, .63, 1),
            Candidate(3, .59, 2),
            Candidate(4, .58, -4),
        ]
        fused = rerank(original)
        self.assertEqual(fused[0].index, 1)
        self.assertCountEqual(fused, original)

    def test_fusion_ties_follow_original_order(self):
        first, second = Candidate(0, .75, 1), Candidate(1, .60, 2)
        self.assertEqual(rerank([first, second]), [first, second])

    def test_visible_lead_is_counted_even_when_both_cutoffs_do_not_pass(self):
        original = [Candidate(0, .75, -1), Candidate(1, .60, 2)]
        baseline, fused = Counts(), Counts()
        for query in (Query("correct", "direct", 0), Query("missing", "absent", None, 0)):
            baseline.add(query, original, require_cross_encoder=False)
            fused.add(query, original, require_cross_encoder=True)
        self.assertEqual((baseline.first, baseline.in_five, fused.first, fused.in_five), (1, 1, 1, 1))
        self.assertEqual((baseline.accepted_correct, fused.accepted_correct), (1, 0))
        self.assertEqual((baseline.accepted_no_answer, fused.accepted_no_answer), (1, 0))
        self.assertEqual((baseline.known_near_first, fused.known_near_first), (1, 1))


if __name__ == "__main__":
    unittest.main()
