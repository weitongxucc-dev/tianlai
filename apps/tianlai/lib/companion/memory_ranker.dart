import 'dart:math' as math;

/// Offline comparison only. Document positions refer to one ordered, already
/// authorized snapshot. Never persist or reuse it across queries with changed
/// permissions, revisions, accounts, or time scopes.
class MemoryRanker {
  MemoryRanker(List<Set<String>> documents) {
    var total = 0;
    for (final (index, terms) in documents.indexed) {
      total += terms.length;
      for (final term in terms) {
        (_postings[term] ??= []).add(index);
      }
    }
    if (total == 0) return;
    final average = total / documents.length;
    for (final terms in documents) {
      // BM25 with binary term presence, k1=1.2 and b=0.75. Repetition
      // shouldn't give a fact extra weight relative to the set-based baseline.
      _weights.add(2.2 / (1 + 1.2 * (0.25 + 0.75 * terms.length / average)));
    }
  }

  final _postings = <String, List<int>>{};
  final _weights = <double>[];

  List<int> bm25(Set<String> question) {
    final scores = <int, double>{};
    for (final term in question) {
      final posting = _postings[term];
      if (posting == null) continue;
      final idf = math.log((_weights.length + 1) / (posting.length + 0.5));
      for (final id in posting) {
        scores[id] = (scores[id] ?? 0) + idf * _weights[id];
      }
    }
    return _top(scores);
  }

  /// Both lists must come from the same snapshot and use the same positions.
  /// RRF avoids treating BM25 scores and cosine similarities as comparable.
  static List<int> fuse(List<int> lexical, List<int> semantic) {
    final scores = <int, double>{};
    for (final list in [lexical, semantic]) {
      for (final (rank, id) in list.indexed) {
        scores[id] = (scores[id] ?? 0) + 1 / (60 + rank + 1);
      }
    }
    return _top(scores);
  }

  static List<int> _top(Map<int, double> scores) {
    final ids = scores.keys.toList()
      ..sort((a, b) {
        final order = scores[b]!.compareTo(scores[a]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    return ids.take(5).toList();
  }
}
