import { DatabaseSync } from 'node:sqlite';
import { createHash } from 'node:crypto';

export const FICTIONAL_A = '这是虚构测试资料。我喜欢散步时听轻音乐。';
export const CORRECTED_A = '这是虚构测试资料。现在我散步时更喜欢听自然声音。';
export const FICTIONAL_B = 'EXCLUDED_B_虚构资料_喜欢深夜爵士';

export class FixtureStore {
  constructor(file) {
    this.db = new DatabaseSync(file);
    this.db.exec(`PRAGMA journal_mode=WAL;
      CREATE TABLE IF NOT EXISTS documents(id TEXT PRIMARY KEY, text TEXT NOT NULL, allowed INTEGER NOT NULL, version INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS document_revisions(id TEXT NOT NULL, version INTEGER NOT NULL, text TEXT NOT NULL, PRIMARY KEY(id,version));
      CREATE TABLE IF NOT EXISTS operations(id TEXT PRIMARY KEY, fingerprint TEXT NOT NULL, result TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS effects(id INTEGER PRIMARY KEY, operation_id TEXT NOT NULL, payload TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS requests(id INTEGER PRIMARY KEY, operation_id TEXT NOT NULL, action TEXT NOT NULL);`);
  }

  seed() {
    const insert = this.db.prepare('INSERT OR IGNORE INTO documents VALUES(?,?,?,1)');
    insert.run('A', FICTIONAL_A, 1);
    insert.run('B', FICTIONAL_B, 0);
    this.db.exec('INSERT OR IGNORE INTO document_revisions SELECT id,version,text FROM documents');
  }

  snapshot(id) {
    const row = this.db.prepare('SELECT * FROM documents WHERE id=?').get(id);
    if (!row || !row.allowed) throw Object.assign(new Error(`Source ${id} is excluded`), { code: 'SOURCE_EXCLUDED' });
    return { id: row.id, text: row.text, version: row.version };
  }

  permitted(id) {
    return this.db.prepare('SELECT allowed FROM documents WHERE id=?').get(id)?.allowed === 1;
  }

  revoke(id) {
    this.db.prepare('UPDATE documents SET allowed=0,version=version+1 WHERE id=?').run(id);
  }

  correct(id, text) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      this.db.prepare('UPDATE documents SET text=?,version=version+1 WHERE id=?').run(text, id);
      this.db.prepare('INSERT INTO document_revisions SELECT id,version,text FROM documents WHERE id=?').run(id);
      this.db.exec('COMMIT');
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  revisions(id) {
    return this.db.prepare('SELECT version,text FROM document_revisions WHERE id=? ORDER BY version').all(id);
  }

  validateSnapshot(snapshot) {
    const current = this.snapshot(snapshot.id);
    if (current.version !== snapshot.version) throw Object.assign(new Error('Source version changed'), { code: 'SOURCE_CHANGED' });
    return current;
  }

  lookup(operationId) {
    this.db.prepare('INSERT INTO requests(operation_id,action) VALUES(?,?)').run(operationId, 'query-original');
    const row = this.db.prepare('SELECT * FROM operations WHERE id=?').get(operationId);
    return row ? { ...row, result: JSON.parse(row.result) } : undefined;
  }

  write(operationId, payload) {
    if (typeof operationId !== 'string' || operationId.length < 8) throw new Error('A stable operationId is required');
    const encoded = JSON.stringify(payload);
    const fingerprint = createHash('sha256').update(encoded).digest('hex');
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const existing = this.lookup(operationId);
      if (existing) {
        if (existing.fingerprint !== fingerprint) throw Object.assign(new Error('Operation ID payload conflict'), { code: 'OPERATION_CONFLICT' });
        this.db.exec('COMMIT');
        return { ...existing.result, replayed: true };
      }
      this.db.prepare('INSERT INTO requests(operation_id,action) VALUES(?,?)').run(operationId, 'write');
      const effect = this.db.prepare('INSERT INTO effects(operation_id,payload) VALUES(?,?)').run(operationId, encoded);
      const result = { operationId, objectId: Number(effect.lastInsertRowid), payload };
      this.db.prepare('INSERT INTO operations VALUES(?,?,?)').run(operationId, fingerprint, JSON.stringify(result));
      this.db.exec('COMMIT');
      return { ...result, replayed: false };
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  naiveWrite(operationId, payload) {
    const effect = this.db.prepare('INSERT INTO effects(operation_id,payload) VALUES(?,?)').run(operationId, JSON.stringify(payload));
    return { operationId, objectId: Number(effect.lastInsertRowid) };
  }

  effects(operationId) {
    return this.db.prepare('SELECT * FROM effects WHERE operation_id=? ORDER BY id').all(operationId);
  }

  requests(operationId) {
    return this.db.prepare('SELECT action FROM requests WHERE operation_id=? ORDER BY id').all(operationId).map(row => row.action);
  }

  close() {
    this.db.close();
  }
}
