import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'companion_memory.dart';
import 'semantic_index.dart';

typedef MemoryEncoder = Future<List<Float32List>> Function(List<String> texts);
typedef MemoryHit = ({CompanionMemory memory, double score});

/// A search hit is a lead, never evidence that the text answers a question.
/// The caller can display the original wording and a link to its source.
class SemanticMemorySearch {
  SemanticMemorySearch(this._store, {MemoryEncoder? encode})
    : _encode = encode ?? (Platform.isAndroid ? _onDevice : null);

  final CompanionMemoryStore _store;
  final MemoryEncoder? _encode;
  static const _channel = MethodChannel('app.yanzhen.tianlai/semantic_memory');

  late final _index = SemanticIndex(_encode!);
  final _reading = <String?, Future<List<CompanionMemory>>>{};
  final _questions = <(String?, String), Future<List<Float32List>>>{};

  Future<List<CompanionMemory>> _active(String? entryId) =>
      _reading.putIfAbsent(
        entryId,
        () => _store.list(forModel: true, entryId: entryId).whenComplete(() {
          _reading.remove(entryId);
        }),
      );

  Future<List<Float32List>> _encodeQuestion(String? entryId, String text) {
    final key = (entryId, text);
    return _questions.putIfAbsent(
      key,
      () => Future.sync(() => _encode!([text])).whenComplete(() {
        _questions.remove(key);
      }),
    );
  }

  static Future<List<Float32List>> _onDevice(List<String> texts) async =>
      await _channel.invokeListMethod<Float32List>('encode', texts) ?? const [];

  static double _cosine(Float32List x, Float32List y) {
    if (x.length != y.length || x.isEmpty) return 0;
    double xy = 0, xx = 0, yy = 0;
    for (var i = 0; i < x.length; i++) {
      xy += x[i] * y[i];
      xx += x[i] * x[i];
      yy += y[i] * y[i];
    }
    final norm = math.sqrt(xx * yy);
    return norm > 0 && norm.isFinite ? xy / norm : 0;
  }

  /// Search is exploratory. A conversational suggestion needs a stronger,
  /// distinct match, and must still be presented as a possible lead.
  static List<MemoryHit> select(
    List<MemoryHit> ranked, {
    required bool chat,
    String? question,
    bool showCompeting = false,
  }) {
    if (ranked.isEmpty) return const [];
    if (chat) {
      final seen = <String>{};
      final distinct = [
        for (final hit in ranked)
          if (seen.add(hit.memory.text.trim())) hit,
      ];
      final first = distinct.first;
      if (first.score < .60) return const [];
      final other = question == null
          ? null
          : _competingSource(question, distinct);
      if (other != null) return showCompeting ? [first, other] : const [];
      if (distinct.length == 1
          ? first.score < .70
          : first.score - distinct[1].score < .10) {
        return const [];
      }
      return [first];
    }
    if (ranked.first.score < .50) return const [];
    final floor = math.max(.45, ranked.first.score - .15);
    return ranked.where((hit) => hit.score >= floor).take(5).toList();
  }

  /// Different current statements about the same wording may refer to
  /// different versions, owners or details. Keep them as leads for review.
  static MemoryHit? _competingSource(String question, List<MemoryHit> ranked) {
    final asked = CompanionMemoryStore.retrievalTerms(question);
    final first = ranked.first.memory;
    final firstTerms = CompanionMemoryStore.retrievalTerms(first.text);
    for (final hit in ranked.skip(1)) {
      if (hit.score < .50) break;
      if (hit.memory.source.id == first.source.id) continue;
      final other = CompanionMemoryStore.retrievalTerms(hit.memory.text);
      final shared = firstTerms.intersection(other);
      if (shared.length * 2 > firstTerms.union(other).length &&
          shared
                  .where(
                    (term) => !term.startsWith('@') && asked.contains(term),
                  )
                  .length >=
              2) {
        return hit;
      }
    }
    return null;
  }

  Future<List<MemoryHit>> find(
    String query, {
    String? entryId,
    bool chat = false,
    bool showCompeting = false,
    void Function()? onAmbiguous,
    bool Function()? cancelled,
  }) async {
    final encode = _encode;
    final question = query.trim();
    if (encode == null || question.isEmpty || cancelled?.call() == true) {
      return const [];
    }
    final active = await _active(entryId);
    final rows = [
      for (final memory in active)
        (key: SemanticIndex.keyFor(memory), memory: memory),
    ];
    _index.reconcile({
      for (final row in rows) row.key: row.memory.expiresAt,
    }, entryId: entryId);
    if (active.isEmpty || cancelled?.call() == true) return const [];
    final vectors = <SemanticKey, Float32List>{
      for (final row in rows) row.key: ?_index.cached(row.key),
    };
    final missing = rows.where((row) => !vectors.containsKey(row.key)).toList();
    try {
      for (var offset = 0; offset < missing.length; offset += 16) {
        if (cancelled?.call() == true) return const [];
        final candidates = missing.sublist(
          offset,
          math.min(offset + 16, missing.length),
        );
        final ids = await _store.currentRecallIds([
          for (final row in candidates) row.memory,
        ]);
        if (cancelled?.call() == true) return const [];
        final batch = [
          for (final row in candidates)
            if (ids.contains(row.memory.id)) row,
        ];
        for (final row in candidates) {
          if (!ids.contains(row.memory.id)) _index.discard(row.key);
        }
        final encoded = await _index.load(batch);
        for (final (i, row) in batch.indexed) {
          final vector = encoded[i];
          if (vector == null) return const [];
          vectors[row.key] = vector;
        }
      }
      if (cancelled?.call() == true) return const [];
      final q = await _encodeQuestion(entryId, question);
      if (q.length != 1 || cancelled?.call() == true) return const [];
      final scored = [
        for (final row in rows)
          if (vectors[row.key] case final v?)
            (memory: row.memory, score: _cosine(q.single, v)),
      ]..sort((a, b) => b.score.compareTo(a.score));
      return _selectCurrent(
        scored,
        chat: chat,
        showCompeting: showCompeting,
        question: question,
        cancelled: cancelled,
        onAmbiguous: onAmbiguous,
      );
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      // An unavailable local model must never trigger an online request.
      return const [];
    }
  }

  Future<List<MemoryHit>> _selectCurrent(
    List<MemoryHit> ranked, {
    required bool chat,
    required bool showCompeting,
    required String question,
    required bool Function()? cancelled,
    required void Function()? onAmbiguous,
  }) async {
    const limit = 5;
    final checked = <MemoryHit>[];
    for (var offset = 0; offset < ranked.length && checked.length < limit;) {
      if (cancelled?.call() == true) return const [];
      final minimum = checked.isEmpty
          ? (chat ? .60 : .50)
          : chat
          // Read the second distinct hit even if it is below the lead floor.
          // Preserve the two-candidate margin decision for sparse libraries.
          ? (checked.length < 2 ? double.negativeInfinity : .50)
          : math.max(.45, checked.first.score - .15);
      final end = math.min(
        offset + (chat ? 16 : limit - checked.length),
        ranked.length,
      );
      final batch = ranked.sublist(offset, end);
      if (batch.first.score < minimum) break;
      final candidates = [...checked, ...batch];
      final ids = await _store.currentRecallIds([
        for (final hit in candidates) hit.memory,
      ]);
      checked.clear();
      final seen = <String>{};
      for (final hit in candidates) {
        if (ids.contains(hit.memory.id)) {
          if (checked.length < limit &&
              (!chat || seen.add(hit.memory.text.trim()))) {
            checked.add(hit);
          }
        } else {
          _index.discard(SemanticIndex.keyFor(hit.memory));
        }
      }
      offset = end;
    }
    if (cancelled?.call() == true) return const [];
    final selected = select(
      checked,
      chat: chat,
      question: question,
      showCompeting: showCompeting,
    );
    if (chat && checked.isNotEmpty && selected.isEmpty) {
      onAmbiguous?.call();
    }
    return selected;
  }
}
