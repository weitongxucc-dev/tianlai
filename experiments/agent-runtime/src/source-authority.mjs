import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { AsyncLocalStorage } from 'node:async_hooks';
import { FixtureStore } from './fixture-store.mjs';

const scopes = new AsyncLocalStorage();
const digest = text => createHash('sha256').update(text).digest('hex');
const dataDir = process.env.OMB_DATA_DIR;
if (!dataDir || !path.isAbsolute(dataDir)) throw new Error('An isolated absolute OMB_DATA_DIR is required');
fs.mkdirSync(dataDir, { recursive: true });
let instance;

export class SourceInvalid extends Error {
  constructor(reason) { super(reason); this.code = 'SOURCE_INVALID'; }
}

export class SourceAuthority extends FixtureStore {
  constructor(file) {
    super(file);
    this.db.exec(`PRAGMA busy_timeout=5000;
      CREATE TABLE IF NOT EXISTS derivations(resource TEXT NOT NULL,digest TEXT NOT NULL,refs TEXT NOT NULL,content TEXT NOT NULL,PRIMARY KEY(resource,digest));
      CREATE TABLE IF NOT EXISTS source_events(sequence INTEGER PRIMARY KEY,action TEXT NOT NULL,detail TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS bound_turns(id TEXT PRIMARY KEY,body TEXT NOT NULL);`);
  }

  event(action, detail) {
    this.db.prepare('INSERT INTO source_events(action,detail) VALUES(?,?)').run(action, JSON.stringify(detail));
  }

  events() {
    return this.db.prepare('SELECT * FROM source_events ORDER BY sequence').all().map(row => ({ ...row, detail: JSON.parse(row.detail) }));
  }

  valid(refs) {
    return refs.length > 0 && refs.every(ref => {
      const current = this.db.prepare('SELECT allowed,version FROM documents WHERE id=?').get(ref.id);
      return current?.allowed === 1 && current.version === ref.version;
    });
  }

  require(refs, reason) {
    if (!this.valid(refs)) {
      this.event('denied', { reason, refs });
      throw new SourceInvalid(reason);
    }
  }

  reference(id) {
    const source = this.snapshot(id);
    return { id: source.id, version: source.version };
  }

  accepts(ref, text) {
    if (!ref || typeof ref.id !== 'string' || !Number.isSafeInteger(ref.version) || !this.valid([ref])) return false;
    return this.snapshot(ref.id).text === text;
  }

  turn(id, sourceId) {
    const source = this.snapshot(sourceId);
    const turn = { person: source.text, bot: '好的。', owner: true, turnId: id, sourceRef: { id: source.id, version: source.version } };
    const previous = this.restoreTurn(id);
    if (previous && JSON.stringify(previous) !== JSON.stringify(turn)) throw new SourceInvalid('A persisted turn cannot be rebound to different source content or version');
    this.db.prepare('INSERT OR IGNORE INTO bound_turns VALUES(?,?)').run(id, JSON.stringify(turn));
    return turn;
  }

  restoreTurn(id) {
    const row = this.db.prepare('SELECT body FROM bound_turns WHERE id=?').get(id);
    return row ? JSON.parse(row.body) : null;
  }

  acceptsTurn(turn) {
    if (typeof turn.turnId !== 'string' || !this.accepts(turn.sourceRef, turn.person)) return false;
    const bound = this.restoreTurn(turn.turnId);
    return !!bound && bound.person === turn.person && bound.bot === turn.bot && bound.owner === turn.owner &&
      bound.sourceRef.id === turn.sourceRef.id && bound.sourceRef.version === turn.sourceRef.version;
  }

  provenance(resource, text) {
    const row = this.db.prepare('SELECT refs FROM derivations WHERE resource=? AND digest=?').get(resource, digest(text));
    return row ? JSON.parse(row.refs) : null;
  }

  remember(resource, text, refs) {
    this.db.prepare('INSERT INTO derivations VALUES(?,?,?,?) ON CONFLICT(resource,digest) DO UPDATE SET refs=excluded.refs').run(resource, digest(text), JSON.stringify(refs), text);
  }

  audit(resource) {
    return this.db.prepare('SELECT content,refs FROM derivations WHERE resource=?').all(resource).map(row => ({ content: row.content, refs: JSON.parse(row.refs) }));
  }

  revoke(id) {
    super.revoke(id);
    this.event('revoked', { id });
  }

  correct(id, text) {
    super.correct(id, text);
    this.event('corrected', { id });
  }

  reallow(id) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const source = this.db.prepare('SELECT * FROM documents WHERE id=?').get(id);
      if (!source || source.allowed) throw new SourceInvalid('Only an existing revoked source can be allowed again');
      this.db.prepare('UPDATE documents SET allowed=1,version=version+1 WHERE id=?').run(id);
      this.db.prepare('INSERT INTO document_revisions SELECT id,version,text FROM documents WHERE id=?').run(id);
      this.event('allowed-again', { id, version: source.version + 1 });
      this.db.exec('COMMIT');
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
    return this.reference(id);
  }
}

export const authority = () => instance ??= new SourceAuthority(path.join(dataDir, 'source-authority.sqlite'));
const references = scope => [...scope.refs.values()];
const rememberRefs = refs => {
  const scope = scopes.getStore();
  if (scope) for (const ref of refs) scope.refs.set(`${ref.id}:${ref.version}`, ref);
};

export function withSources(refs, action) {
  authority().require(refs, 'scope');
  return scopes.run({ refs: new Map(refs.map(ref => [`${ref.id}:${ref.version}`, ref])) }, action);
}

const currentRefs = () => {
  const scope = scopes.getStore();
  if (!scope) throw new SourceInvalid('No source-bound execution scope');
  const refs = references(scope);
  authority().require(refs, 'current execution');
  return refs;
};

function protectedFile(resource) {
  const relative = path.relative(dataDir, resource).split(path.sep).join('/');
  return /^workspaces\/[^/]+\/(?:MEMORY\.md|memory\/.*\.md)$/.test(relative) || ['profile-learned.json', 'about-me.md'].includes(relative);
}

export function guardedRead(resource, text) {
  if (!protectedFile(resource)) return text;
  if (!text.trim()) return text;
  const refs = authority().provenance(resource, text);
  if (!refs || !authority().valid(refs)) {
    authority().event('read-denied', { resource, digest: digest(text), refs });
    return '';
  }
  rememberRefs(refs);
  return text;
}

export function guardedWrite(resource, data, write) {
  if (!protectedFile(resource)) return write();
  const store = authority();
  store.db.exec('BEGIN IMMEDIATE');
  try {
    const refs = currentRefs();
    if (fs.existsSync(resource)) {
      const previous = fs.readFileSync(resource, 'utf8');
      const previousRefs = store.provenance(resource, previous);
      if (!previousRefs) store.remember(resource, previous, []);
    }
    const text = Buffer.from(data).toString('utf8');
    const result = write();
    store.remember(resource, text, refs);
    store.event('derived-write', { resource, digest: digest(text), refs });
    store.db.exec('COMMIT');
    return result;
  } catch (error) {
    store.db.exec('ROLLBACK');
    store.event('write-denied', { resource, reason: error.message });
    throw error;
  }
}

export async function guardedModel(engine, prompt, options) {
  const store = authority();
  store.db.exec('BEGIN IMMEDIATE');
  let pending;
  try {
    const refs = currentRefs();
    store.event('model-send', { refs, promptHash: digest(prompt) });
    pending = engine.generateText(prompt, options);
    store.db.exec('COMMIT');
  } catch (error) {
    store.db.exec('ROLLBACK');
    store.event('send-denied', { reason: error.message });
    throw error;
  }
  const answer = await pending;
  try { currentRefs(); }
  catch (error) { store.event('result-rejected', { reason: error.message }); throw error; }
  return answer;
}

export function captureInputs(batches) {
  return batches.flatMap(batch => {
    const turns = batch.turns.filter(turn => authority().acceptsTurn(turn));
    if (turns.length !== batch.turns.length) authority().event('capture-filtered', { threadId: batch.threadId, rejected: batch.turns.length - turns.length });
    return turns.length ? [{ ...batch, turns }] : [];
  });
}

export function dreamInputs(conversations) {
  return conversations.filter(conversation => {
    const people = conversation.lines.filter(line => line.by === 'person');
    const allowed = conversation.lines.length === 1 && people.length === 1 && authority().accepts(conversation.sourceRef, people[0].text);
    if (!allowed) authority().event('dream-filtered', { threadId: conversation.threadId });
    return allowed;
  });
}

export function rememberUndo(resource, entryId, text) {
  authority().remember(`journal:${entryId}:${resource}`, text, authority().provenance(resource, text) ?? []);
}

export function allowUndo(resource, text, entryId) {
  if (!text.trim()) return true;
  const refs = authority().provenance(`journal:${entryId}:${resource}`, text);
  if (!refs || !authority().valid(refs)) {
    authority().event('undo-denied', { resource, refs });
    return false;
  }
  rememberRefs(refs);
  return true;
}

export function allowSearch(botId, file, indexedText) {
  const resource = path.join(dataDir, 'workspaces', botId, file);
  const refs = authority().provenance(`index:${resource}`, indexedText);
  if (!refs || !authority().valid(refs)) return false;
  rememberRefs(refs);
  return true;
}

export function indexProvenance(botId, file, text) {
  const resource = path.join(dataDir, 'workspaces', botId, file);
  if (!fs.existsSync(resource)) return false;
  const raw = fs.readFileSync(resource, 'utf8');
  const refs = authority().provenance(resource, raw);
  if (!refs || !authority().valid(refs)) return false;
  authority().remember(`index:${resource}`, text, refs);
  return true;
}

export function readProfile() {
  const resource = path.join(dataDir, 'about-me.md');
  return fs.existsSync(resource) ? guardedRead(resource, fs.readFileSync(resource, 'utf8')) : '';
}

export function writeProfile(text) {
  const resource = path.join(dataDir, 'about-me.md');
  return guardedWrite(resource, text, () => fs.writeFileSync(resource, text, { mode: 0o600 }));
}
