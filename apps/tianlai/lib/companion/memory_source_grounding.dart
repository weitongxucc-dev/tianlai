import 'package:sqflite/sqflite.dart';

import 'companion_memory.dart';

/// Checks one already scoped memory's source and quote in one read. Literal
/// provenance does not establish that the quotation answers a question.
Future<bool> hasOriginalQuote(
  DatabaseExecutor db,
  CompanionMemory memory,
) async {
  final quote = memory.text.trim();
  if (quote.isEmpty || !memory.isCurrent) return false;

  final source = memory.source;
  final rows = await db.rawQuery(
    '''
SELECT 1 FROM entries e
LEFT JOIN entries p ON p.id = e.parent_id
WHERE e.id = ? AND e.revision = ? AND p.revision IS ?
  AND e.allow_ai = 1 AND (e.parent_id IS NULL OR p.allow_ai = 1)
  AND instr(e.body, ?) > 0
''',
    [source.id, source.revision, source.parentRevision, quote],
  );
  return rows.isNotEmpty;
}
