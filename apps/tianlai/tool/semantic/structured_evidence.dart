import 'package:sqflite/sqflite.dart';
import 'package:tianlai/companion/companion_memory.dart';

enum EvidenceConclusion { supports, insufficient }

enum EvidenceStatus {
  outsideScope,
  unavailable,
  invalidSpan,
  insufficient,
  leadOnly,
}

typedef EvidenceClaim = ({
  String requestId,
  MemorySource source,
  int start,
  int end,
  String quote,
  EvidenceConclusion conclusion,
});

typedef EvidenceResult = ({EvidenceStatus status, String? literalQuote});

/// Offsets are zero-based UTF-16 code units. The end is exclusive.
EvidenceClaim? parseEvidenceClaim(Map<String, Object?> json) {
  if (json case {
    'requestId': final String request,
    'sourceId': final String sourceId,
    'revision': final int revision,
    'parentRevision': final Object? parentRevision,
    'start': final int start,
    'end': final int end,
    'quote': final String quote,
    'conclusion': final String kind,
  }) {
    final conclusion = switch (kind) {
      'supports' => EvidenceConclusion.supports,
      'insufficient' => EvidenceConclusion.insufficient,
      _ => null,
    };
    if (conclusion == null ||
        (parentRevision != null && parentRevision is! int)) {
      return null;
    }
    return (
      requestId: request,
      source: (
        id: sourceId,
        revision: revision,
        parentRevision: parentRevision as int?,
      ),
      start: start,
      end: end,
      quote: quote,
      conclusion: conclusion,
    );
  }
  return null;
}

/// The request and eligible versions come from the host, outside model output.
/// The database, rather than the model, supplies the body and current grant.
/// A relevance claim can become a reviewable lead after this check.
Future<EvidenceResult> checkEvidenceClaim(
  DatabaseExecutor db, {
  required EvidenceClaim claim,
  required String requestId,
  required Set<MemorySource> inScope,
}) async {
  if (claim.requestId != requestId || !inScope.contains(claim.source)) {
    return (status: EvidenceStatus.outsideScope, literalQuote: null);
  }
  final rows = await db.rawQuery(
    '''
SELECT e.body FROM entries e
LEFT JOIN entries p ON p.id = e.parent_id
WHERE e.id = ? AND e.revision = ? AND p.revision IS ?
  AND e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)
''',
    [claim.source.id, claim.source.revision, claim.source.parentRevision],
  );
  if (rows.isEmpty) {
    return (status: EvidenceStatus.unavailable, literalQuote: null);
  }

  final body = rows.single['body'] as String;
  if (claim.start < 0 ||
      claim.end <= claim.start ||
      claim.end > body.length ||
      !_isBoundary(body, claim.start) ||
      !_isBoundary(body, claim.end) ||
      claim.quote.trim().isEmpty ||
      body.substring(claim.start, claim.end) != claim.quote) {
    return (status: EvidenceStatus.invalidSpan, literalQuote: null);
  }
  if (claim.conclusion == EvidenceConclusion.insufficient) {
    return (status: EvidenceStatus.insufficient, literalQuote: null);
  }
  return (status: EvidenceStatus.leadOnly, literalQuote: claim.quote);
}

bool _isBoundary(String text, int index) {
  if (index == 0 || index == text.length) return true;
  final before = text.codeUnitAt(index - 1);
  final after = text.codeUnitAt(index);
  return !(before >= 0xd800 &&
      before <= 0xdbff &&
      after >= 0xdc00 &&
      after <= 0xdfff);
}
