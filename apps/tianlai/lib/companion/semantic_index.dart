import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'companion_memory.dart';

typedef SemanticKey = (
  String id,
  MemorySource source,
  int revision,
  Digest text,
);

/// Per-search-instance index. Only keys and numeric vectors outlive a lookup.
final class SemanticIndex {
  SemanticIndex(this._encode);

  final Future<List<Float32List>> Function(List<String>) _encode;
  final _cache = <SemanticKey, Float32List>{};
  final _pending = <SemanticKey, Completer<Float32List?>>{};
  final _expiry = <SemanticKey, DateTime>{};
  static const _budget = 24 * 1024 * 1024;
  var _bytes = 0;

  static SemanticKey keyFor(CompanionMemory memory) => (
    memory.id,
    memory.source,
    memory.revision,
    sha256.convert(utf8.encode(memory.text)),
  );

  void reconcile(Map<SemanticKey, DateTime?> active, {String? entryId}) {
    final now = DateTime.now();
    final keys = {..._cache.keys, ..._pending.keys};
    for (final key in keys) {
      if (entryId == null || key.$2.id == entryId) {
        if (!active.containsKey(key)) discard(key);
      } else if (_expiry[key]?.isAfter(now) == false) {
        discard(key);
      }
    }
    for (final key in keys) {
      if (!active.containsKey(key)) continue;
      final expires = active[key];
      if (expires == null) {
        _expiry.remove(key);
      } else {
        _expiry[key] = expires;
      }
    }
  }

  void discard(SemanticKey key) {
    _expiry.remove(key);
    _pending.remove(key);
    _removeVector(key);
  }

  void _removeVector(SemanticKey key) {
    final removed = _cache.remove(key);
    if (removed != null) _bytes -= removed.lengthInBytes;
  }

  Float32List? cached(SemanticKey key) => _cache[key];

  /// Called with only authorized rows and no more than the encoder's batch size.
  Future<List<Float32List?>> load(
    List<({SemanticKey key, CompanionMemory memory})> rows,
  ) {
    final jobs =
        <({SemanticKey key, String text, Completer<Float32List?> job})>[];
    final futures = <Future<Float32List?>>[];
    for (final (:key, :memory) in rows) {
      final saved = _cache[key];
      if (saved != null) {
        futures.add(Future.value(saved));
        continue;
      }
      final job = _pending.putIfAbsent(key, () {
        final created = Completer<Float32List?>();
        jobs.add((key: key, text: memory.text, job: created));
        if (memory.expiresAt case final expiry?) _expiry[key] = expiry;
        return created;
      });
      futures.add(job.future);
    }
    final result = Future.wait(futures);
    if (jobs.isNotEmpty) unawaited(_fill(jobs));
    return result;
  }

  Future<void> _fill(
    List<({SemanticKey key, String text, Completer<Float32List?> job})> jobs,
  ) async {
    try {
      final vectors = await _encode([for (final item in jobs) item.text]);
      for (final (i, item) in jobs.indexed) {
        final vector = vectors.length == jobs.length
            ? Float32List.fromList(vectors[i])
            : null;
        if (_pending[item.key] == item.job) {
          _pending.remove(item.key);
          if (vector != null &&
              vector.isNotEmpty &&
              _bytes + vector.lengthInBytes <= _budget &&
              _expiry[item.key]?.isAfter(DateTime.now()) != false) {
            _cache[item.key] = vector;
            _bytes += vector.lengthInBytes;
          } else {
            _expiry.remove(item.key);
          }
        }
        item.job.complete(vector);
      }
    } catch (error, stack) {
      for (final item in jobs) {
        if (_pending[item.key] == item.job) discard(item.key);
        if (!item.job.isCompleted) item.job.completeError(error, stack);
      }
    }
  }
}
