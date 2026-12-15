/// MiniLM's zero logit cutoff was used in Preview 43. Keeping it fixed lets
/// the replay measure the effect of checking both views on new conversations.
const _minimum = 0.0;

enum FollowupEvidenceCheck { original, withClue, both }

bool supportsFollowupLead({
  required double? original,
  required double? withClue,
  FollowupEvidenceCheck check = FollowupEvidenceCheck.both,
}) {
  bool passes(double? score) =>
      score != null && score.isFinite && score >= _minimum;

  // A model score can retain a source for review. Only the original question
  // can define what a later verification step would need to establish.
  return switch (check) {
    FollowupEvidenceCheck.original => passes(original),
    FollowupEvidenceCheck.withClue => passes(withClue),
    FollowupEvidenceCheck.both => passes(original) && passes(withClue),
  };
}
