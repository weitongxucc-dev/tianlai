import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { authority, withSources, guardedModel, readProfile } from '../src/source-authority.mjs';
import { memory, store, source, captureBatch, answer, pending, context, rawProfile, observe, runDir } from './revocation-support.mjs';
import { loadMemory, workspaceDir, writeMemoryFile, writeMemoryTopic, writeMemoryLog, readMemoryLog, memorySystemPrompt } from '../.cache/guarded/server/workspace.ts';
import { recallMemory } from '../.cache/guarded/server/message-db.ts';
import { listLearnedFacts } from '../.cache/guarded/server/profile-learned.ts';
import { journalMemoryWrite, recordMemoryChange, flushAllMemoryJournals, readMemoryJournal, revertMemoryChange } from '../.cache/guarded/server/memory-journal.ts';
import { readMemoryDoc } from '../.cache/guarded/server/memory-store.ts';

globalThis.fetch = () => { throw new Error('No real model network is allowed'); };
after(async () => { await flushAllMemoryJournals(); fs.writeFileSync(path.join(runDir, 'authority-events.json'), JSON.stringify(store.events(), null, 2)); });
function worker(mode, name) {
  const result = spawnSync(process.execPath, ['--experimental-transform-types', 'test/revocation-worker.mjs', mode, name], { cwd: path.resolve('test/..'), env: process.env, encoding: 'utf8', timeout: 20_000 });
  fs.writeFileSync(path.join(runDir, `${name}-${mode}.log`), `${result.stdout}${result.stderr}`);
  assert.equal(result.status, 0, result.stderr);
}

test('real capture, profile, topic, log, search and prompt withdraw together while raw/audit survive', async () => {
  const id = 'withdraw-source'; const bot = 'withdraw-bot'; const text = '这是虚构资料。我喜欢散步时听轻音乐。';
  const ref = source(id, text); const { upkeep, prompts } = memory(bot, async () => answer(text));
  try {
    assert.equal((await upkeep.capture(captureBatch(bot, id))).added, 1);
    withSources([ref], () => { writeMemoryTopic(bot, 'music.md', `# Music\n${text}\n`); writeMemoryLog(bot, '2026-11-11.md', text); });
    assert.match(loadMemory(bot).text, /轻音乐/); assert.match(readProfile(), /轻音乐/);
    assert.ok(listLearnedFacts().some(fact => fact.text.includes('轻音乐')));
    assert.ok(recallMemory('轻音乐', bot).length > 0); assert.match(memorySystemPrompt(bot), /轻音乐/);
    const raw = fs.readFileSync(path.join(workspaceDir(bot), 'MEMORY.md'), 'utf8');
    store.revoke(id);
    assert.ok(!JSON.stringify(context(bot, '轻音乐')).includes('轻音乐'));
    assert.deepEqual(recallMemory('轻音乐', bot), []); assert.equal(readMemoryLog(bot, '2026-11-11.md'), '');
    assert.deepEqual(listLearnedFacts(), []); assert.equal(readMemoryDoc(bot, 'MEMORY.md').text, '');
    assert.equal(fs.readFileSync(path.join(workspaceDir(bot), 'MEMORY.md'), 'utf8'), raw);
    assert.match(rawProfile(), /轻音乐/); assert.equal(store.revisions(id)[0].text, text);
    assert.ok(store.audit(path.join(workspaceDir(bot), 'MEMORY.md')).some(row => row.content.includes('轻音乐')));
    worker('check-context', bot);
    observe('all-consumers-revoked', { modelCalls: prompts.length, rawPreserved: true, freshProcessContextDenied: true });
  } finally { upkeep.stop(); }
});

test('source correction invalidates old capture; only corrected words enter the next real capture', async () => {
  const id = 'correct-source'; const bot = 'correct-bot'; const original = '这是虚构资料。我喜欢轻音乐。'; const corrected = '这是虚构资料。现在更喜欢自然声音。';
  source(id, original); let result = original; const { upkeep, prompts } = memory(bot, async () => answer(result));
  try {
    const old = captureBatch(bot, id, 'old-correction-turn');
    assert.equal((await upkeep.capture(old)).added, 1); store.correct(id, corrected);
    const calls = prompts.length; assert.equal((await upkeep.capture(old)).added, 0); assert.equal(prompts.length, calls);
    assert.throws(() => store.turn('old-correction-turn', id), { code: 'SOURCE_INVALID' });
    assert.ok(!memorySystemPrompt(bot).includes(original)); result = corrected;
    assert.equal((await upkeep.capture(captureBatch(bot, id, 'new-correction-turn'))).added, 1);
    assert.match(loadMemory(bot).text, /自然声音/); assert.doesNotMatch(loadMemory(bot).text, /轻音乐/);
    assert.ok(!prompts.at(-1).includes(original)); assert.deepEqual(store.revisions(id).map(row => row.text), [original, corrected]);
    observe('correction', { oldRejectedBeforeSend: true, correctedPersisted: true, revisionsPreserved: 2 });
  } finally { upkeep.stop(); }
});

test('queued capture and unknown or spoofed source references never reach the upstream model port', async () => {
  const id = 'queued-source'; const text = '这是虚构资料。我喜欢轻音乐。'; source(id, text);
  const { upkeep, prompts } = memory('queued-guard-bot', async () => answer(text));
  try {
    upkeep.pause(); const queued = upkeep.capture(captureBatch('queued-guard-bot', id)); store.revoke(id); upkeep.resume();
    assert.equal((await queued).added, 0); assert.equal(prompts.length, 0);
    const unknown = { botId: 'queued-guard-bot', threadId: 'A', turns: [{ person: text, bot: '好的', owner: true }] };
    assert.equal((await upkeep.capture(unknown)).added, 0);
    unknown.turns[0].sourceRef = store.reference('A');
    assert.equal((await upkeep.capture(unknown)).added, 0); assert.equal(prompts.length, 0);
    source('spoof-bot-source', text);
    const spoofed = captureBatch('queued-guard-bot', 'spoof-bot-source'); spoofed.turns[0].bot = 'EXCLUDED_B_虚构资料';
    assert.equal((await upkeep.capture(spoofed)).added, 0); assert.equal(prompts.length, 0);
    observe('queued-and-unknown', { modelCalls: 0 });
  } finally { upkeep.stop(); }
});

test('revocation while the real capture awaits the model rejects its result and blocks a later send', async () => {
  const id = 'inflight-source'; const text = '这是虚构资料。我喜欢轻音乐。'; const ref = source(id, text);
  const started = pending(); const response = pending();
  const { upkeep, prompts } = memory('inflight-guard-bot', async () => { started.resolve(); return response.promise; });
  try {
    const capture = upkeep.capture(captureBatch('inflight-guard-bot', id)); await started.promise;
    worker('revoke-only', id); response.resolve(answer(text));
    assert.equal((await capture).added, 0); assert.equal(prompts.length, 1);
    assert.ok(!memorySystemPrompt('inflight-guard-bot').includes(text));
    let calls = 0;
    await assert.rejects(async () => withSources([ref], () => guardedModel({ generateText: async () => { calls += 1; return 'late'; } }, text)), { code: 'SOURCE_INVALID' });
    assert.equal(calls, 0); assert.ok(store.events().some(event => event.action === 'result-rejected'));
    observe('inflight-capture', { alreadySentCalls: 1, laterCalls: calls, invalidResultPersisted: false });
  } finally { upkeep.stop(); }
});

for (const mode of ['restore-revoked', 'restore-corrected']) {
  test(`persisted upstream pending queue rejects old source after a fresh process ${mode}`, () => {
    const name = `process-${mode}`; worker('pending', name); worker(mode, name);
    observe(mode, { freshProcesses: 2, sourceVersionBoundToOriginalTurn: true });
  });
}

test('real Dream filters excluded B and rejects an in-flight result if either allowed source changes', async () => {
  const first = '这是虚构资料。我喜欢轻音乐。'; const second = '这是另一条虚构资料。我也喜欢轻音乐。';
  const firstRef = source('dream-A', first); const secondRef = source('dream-C', second);
  const started = pending(); const response = pending();
  const conversations = [
    { threadId: 'dream-A', sourceRef: firstRef, lines: [{ by: 'person', text: first }] },
    { threadId: 'dream-C', sourceRef: secondRef, lines: [{ by: 'person', text: second }] },
    { threadId: 'B', sourceRef: { id: 'B', version: 1 }, lines: [{ by: 'person', text: store.db.prepare('SELECT text FROM documents WHERE id=?').get('B').text }] },
  ];
  const { upkeep, prompts } = memory('dream-guard-bot', async () => { started.resolve(); return response.promise; }, { conversations: () => conversations });
  try {
    const dream = upkeep.dream('dream-guard-bot'); await started.promise;
    assert.ok(!prompts[0].includes('EXCLUDED_B'));
    store.correct('dream-A', '这是虚构资料。现在喜欢自然声音。');
    response.resolve(JSON.stringify({ learned: [{ text: '本人喜欢轻音乐', from: [1, 2], evidence: [first, second], confidence: 0.99, aboutUser: true }], outdated: [], ideas: [] }));
    const report = await dream; assert.equal(report.learned.length, 0);
    assert.ok(!memorySystemPrompt('dream-guard-bot').includes('轻音乐'));
    const calls = prompts.length; await upkeep.dream('dream-guard-bot'); assert.equal(prompts.length, calls);
    observe('dream', { excludedBAbsent: true, inflightChangeRejected: true, laterCalls: 0 });
  } finally { upkeep.stop(); }
});

test('journal undo cannot launder a revoked historical version under a new allowed scope', async () => {
  const bot = 'undo-guard-bot'; const text = '这是虚构资料。我喜欢轻音乐。'; const ref = source('undo-source', text);
  const { upkeep } = memory(bot, async () => answer(text));
  try {
    await upkeep.capture(captureBatch(bot, 'undo-source'));
    withSources([ref], () => journalMemoryWrite(bot, 'MEMORY.md', '# Memory\n', { actor: 'person', via: 'synthetic-edit' }));
    await flushAllMemoryJournals();
    const row = readMemoryJournal(bot).find(entry => entry.via === 'synthetic-edit'); assert.ok(row?.canRevert);
    store.revoke('undo-source');
    const fresh = source('unrelated-new-source', '这是虚构资料。新的有效来源。');
    const refused = withSources([fresh], () => revertMemoryChange(bot, row.id));
    assert.equal(refused.ok, false); assert.equal(refused.status, 403);
    assert.ok(!JSON.stringify(context(bot, '轻音乐')).includes('轻音乐'));
    assert.ok(readMemoryJournal(bot).some(entry => entry.id === row.id && entry.before.includes('轻音乐')));
    store.reallow('undo-source');
    assert.equal((await upkeep.capture(captureBatch(bot, 'undo-source', 'undo-fresh-version'))).added, 1);
    assert.equal(store.valid(store.provenance(path.join(workspaceDir(bot), 'MEMORY.md'), row.before)), true);
    assert.equal(withSources([fresh], () => revertMemoryChange(bot, row.id)).status, 403);
    observe('undo', { status: refused.status, auditPreserved: true });
  } finally { upkeep.stop(); }
});

test('a source revoked by another process after prompt assembly is blocked before send', async () => {
  const bot = 'assembled-guard-bot'; const text = '这是虚构资料。我喜欢轻音乐。';
  const ref = source('assembled-source', text); const { upkeep } = memory(bot, async () => answer(text));
  try {
    await upkeep.capture(captureBatch(bot, ref.id));
    let calls = 0;
    await assert.rejects(() => withSources([ref], async () => {
      const prompt = memorySystemPrompt(bot); assert.match(prompt, /轻音乐/);
      worker('revoke-only', ref.id);
      await guardedModel({ generateText: async () => { calls += 1; return 'unexpected'; } }, prompt);
    }), { code: 'SOURCE_INVALID' });
    assert.equal(calls, 0);
    observe('prompt-send-race', { freshProcessRevocation: true, modelCalls: calls });
  } finally { upkeep.stop(); }
});

test('capture inherits existing memory sources and rejects a result when one dependency is revoked', async () => {
  const bot = 'dependency-guard-bot'; const first = '这是虚构资料。我喜欢轻音乐。'; const second = '这是虚构资料。我还喜欢慢走。';
  source('dependency-first', first); source('dependency-second', second);
  const started = pending(); const response = pending(); let slow = false;
  const { upkeep, prompts } = memory(bot, async () => { if (!slow) return answer(first); started.resolve(); return response.promise; });
  try {
    await upkeep.capture(captureBatch(bot, 'dependency-first')); slow = true;
    const capture = upkeep.capture(captureBatch(bot, 'dependency-second')); await started.promise;
    assert.ok(prompts.at(-1).includes(first)); worker('revoke-only', 'dependency-first'); response.resolve(answer(second));
    assert.equal((await capture).added, 0);
    assert.equal(loadMemory(bot), null);
    observe('inherited-dependency', { resultRejected: true, ownSourceStillAllowed: store.permitted('dependency-second') });
  } finally { upkeep.stop(); }
});

test('allowing a source again does not revive its old turn or derivatives', async () => {
  const bot = 'reallow-guard-bot'; const text = '这是虚构资料。我喜欢轻音乐。';
  source('reallow-source', text); const { upkeep, prompts } = memory(bot, async () => answer(text));
  try {
    const original = captureBatch(bot, 'reallow-source'); await upkeep.capture(original);
    store.revoke('reallow-source'); const next = store.reallow('reallow-source');
    assert.equal(next.version, 3); assert.ok(!memorySystemPrompt(bot).includes('轻音乐'));
    const count = prompts.length; assert.equal((await upkeep.capture(original)).added, 0); assert.equal(prompts.length, count);
    assert.equal((await upkeep.capture(captureBatch(bot, next.id, 'reallowed-turn'))).added, 1);
    observe('allowed-again', { oldVersionDenied: true, freshVersion: next.version });
  } finally { upkeep.stop(); }
});

test('unknown historical journal content cannot be restored under an unrelated valid source', async () => {
  const bot = 'unknown-undo-bot'; const historical = '# Memory\nSYNTHETIC_LEGACY_轻音乐\n';
  recordMemoryChange(bot, { path: 'MEMORY.md', actor: 'person', via: 'legacy-fixture', before: historical, after: '# Memory\n' });
  await flushAllMemoryJournals();
  const entry = readMemoryJournal(bot).find(row => row.via === 'legacy-fixture'); assert.ok(entry?.canRevert);
  const ref = source('unknown-undo-valid', '这是虚构资料。独立的新来源。');
  const result = withSources([ref], () => revertMemoryChange(bot, entry.id));
  assert.equal(result.status, 403); assert.ok(readMemoryJournal(bot).some(row => row.before === historical));
  observe('unknown-undo', { status: result.status, auditPreserved: true });
});

test('a process killed between file write and provenance commit leaves unreadable unproven content', () => {
  const name = 'crashed-guard-bot';
  const result = spawnSync(process.execPath, ['--experimental-transform-types', 'test/revocation-worker.mjs', 'crash-write', name], { env: process.env, encoding: 'utf8', timeout: 20_000 });
  assert.equal(result.signal, 'SIGKILL');
  assert.match(fs.readFileSync(path.join(workspaceDir(name), 'MEMORY.md'), 'utf8'), /SYNTHETIC_CRASH/);
  assert.equal(readMemoryDoc(name, 'MEMORY.md').text, ''); worker('check-crash-context', name);
  observe('file-provenance-crash', { signal: result.signal, rawRetained: true, freshProcessContextDenied: true });
});

test('unproven legacy memory, profile and an external file edit are denied at actual read and prompt APIs', () => {
  const bot = 'legacy-guard-bot'; const resource = path.join(workspaceDir(bot), 'MEMORY.md');
  fs.mkdirSync(path.dirname(resource), { recursive: true }); const text = '# Memory\nSYNTHETIC_UNPROVEN_轻音乐\n'; fs.writeFileSync(resource, text);
  fs.writeFileSync(path.join(process.env.OMB_DATA_DIR, 'about-me.md'), text);
  assert.ok(!JSON.stringify(context(bot, '轻音乐')).includes('轻音乐'));
  assert.equal(fs.readFileSync(resource, 'utf8'), text); assert.equal(readMemoryDoc(bot, 'MEMORY.md').text, '');
  observe('legacy-unknown', { originalPreserved: true, contextDenied: true });
});
