import 'dart:math' as math;
import 'dart:typed_data';

const _minimum = 0.55;
const _coverageWeight = 0.25;
final _boundary = RegExp(r'[\s，,。！？!?；;：:、]+');
final _unit = RegExp(r'[A-Za-z0-9]+|[^\s]', unicode: true);

List<String> _passages(String text) {
  final clauses = text
      .split(_boundary)
      .where((clause) => _unit.allMatches(clause).length >= 6)
      .toList();
  if (clauses.length >= 2) return [text, clauses.first, clauses.last];
  final units = _unit.allMatches(text).toList();
  if (units.length < 12) return [text];
  final leftEnd = units[(units.length * 3 - 1) ~/ 5].end;
  final rightStart = units[units.length * 2 ~/ 5].start;
  return [text, text.substring(0, leftEnd), text.substring(rightStart)];
}

double _cosine(Float32List a, Float32List b) {
  var dot = 0.0, aSquared = 0.0, bSquared = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    aSquared += a[i] * a[i];
    bSquared += b[i] * b[i];
  }
  return dot / math.sqrt(aSquared * bSquared);
}

/// Experimental filter for a previously retrieved lead. A true result reflects
/// similarity, and callers still need separate checks for evidence and scope.
Future<bool> supportsMemoryLead(
  String question,
  String fact,
  Future<List<Float32List>> Function(List<String>) encode,
) async {
  question = question.trim();
  fact = fact.trim();
  if (question.isEmpty || fact.isEmpty) return false;

  final questionParts = _passages(question);
  final factParts = _passages(fact);
  // At most three texts per side, so a single batch stays below 16.
  final texts = {...questionParts, ...factParts}.toList();
  final encoded = await encode(texts);
  if (encoded.length != texts.length ||
      encoded.isEmpty ||
      encoded.first.isEmpty ||
      encoded.any((v) => v.length != encoded.first.length)) {
    return false;
  }
  final vectors = Map.fromIterables(texts, encoded);
  double similarity(String a, String b) => _cosine(vectors[a]!, vectors[b]!);
  final whole = similarity(question, fact);
  if (!whole.isFinite || whole < _minimum) return false;

  var coverage = whole;
  if (questionParts.length > 1) {
    coverage = 1;
    for (final part in questionParts.skip(1)) {
      var best = -1.0;
      for (final passage in factParts) {
        final score = similarity(part, passage);
        if (!score.isFinite) return false;
        best = math.max(best, score);
      }
      coverage = math.min(coverage, best);
    }
  }
  return whole * (1 - _coverageWeight) + coverage * _coverageWeight >= _minimum;
}
