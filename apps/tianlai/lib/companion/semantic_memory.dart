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
  static List<MemoryHit> select(List<MemoryHit> ranked, {required bool chat}) {
    if (ranked.isEmpty) return const [];
    if (chat) {
      if (ranked.first.score < .60 ||
          (ranked.length == 1
              ? ranked.first.score < .70
              : ranked.first.score - ranked[1].score < .10)) {
        return const [];
      }
      return [ranked.first];
    }
    if (ranked.first.score < .50) return const [];
    final floor = math.max(.45, ranked.first.score - .15);
    return ranked.where((hit) => hit.score >= floor).take(5).toList();
  }

  Future<List<MemoryHit>> find(
    String query, {
    String? entryId,
    bool chat = false,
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
    required bool Function()? cancelled,
    required void Function()? onAmbiguous,
  }) async {
    final limit = chat ? 2 : 5;
    final checked = <MemoryHit>[];
    for (var offset = 0; offset < ranked.length && checked.length < limit;) {
      if (cancelled?.call() == true) return const [];
      final minimum = checked.isEmpty
          ? (chat ? .60 : .50)
          : (chat
                ? double.negativeInfinity
                : math.max(.45, checked.first.score - .15));
      final end = math.min(offset + limit - checked.length, ranked.length);
      final batch = ranked.sublist(offset, end);
      if (batch.first.score < minimum) break;
      final candidates = [...checked, ...batch];
      final ids = await _store.currentRecallIds([
        for (final hit in candidates) hit.memory,
      ]);
      checked.clear();
      for (final hit in candidates) {
        if (ids.contains(hit.memory.id)) {
          checked.add(hit);
        } else {
          _index.discard(SemanticIndex.keyFor(hit.memory));
        }
      }
      offset = end;
    }
    if (cancelled?.call() == true) return const [];
    final selected = select(checked, chat: chat);
    if (chat && checked.isNotEmpty && selected.isEmpty) {
      onAmbiguous?.call();
    }
    return selected;
  }
}
