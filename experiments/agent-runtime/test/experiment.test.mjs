import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { runDir, experiment, record, until, deferred, fixture, runtimeFixture, enqueue, memoryFixture, batch, modelAnswer, routineFixture } from './support.mjs';
import { FICTIONAL_A, CORRECTED_A, FICTIONAL_B } from '../src/fixture-store.mjs';
import { ensureWorkspace, loadMemory, writeMemoryFile, writeMemoryTopic, writeMemoryLog, searchMemoryFiles } from '../.cache/runnable/server/workspace.ts';
import { forgetInNotes, botMemoryUpdate } from '../.cache/runnable/server/memory-forget.ts';
import { passageMatcher } from '../.cache/runnable/server/memory-entries.ts';
import { rememberForgotten, isForgotten } from '../.cache/runnable/server/profile-learned.ts';
import { journalMemoryWrite, flushMemoryJournal, flushAllMemoryJournals, readMemoryJournal, revertMemoryChange } from '../.cache/runnable/server/memory-journal.ts';
import { nextOccurrence } from '../.cache/runnable/server/routine-schedules.ts';
import { nextDueOf } from '../.cache/runnable/server/routine-due.ts';
import { SendSequencer, acceptedSendMatch, sendFingerprint } from '../.cache/runnable/server/send-idempotency.ts';
import { createChatToolApproval } from '../.cache/runnable/server/drivers/chat-tool-approval.ts';

globalThis.fetch = () => { throw new Error('Network calls are forbidden in the runtime experiment'); };
after(async () => { await flushAllMemoryJournals(); });

function worker(mode, name, protection, model) {
  const result = spawnSync(process.execPath, ['--experimental-transform-types', 'test/worker.mjs', mode, name, protection ?? 'protected', model ?? 'stub-alpha'], {
    cwd: experiment, env: process.env, encoding: 'utf8', timeout: 20_000,
  });
  fs.writeFileSync(path.join(runDir, `${name}-${mode}.log`), `${result.stdout ?? ''}\n${result.stderr ?? ''}`);
  record('worker-exit', name, { mode, exitCode: result.status, signal: result.signal, error: result.error?.message });
  return result;
}

test('source tool excludes B and correction invalidates the original A snapshot [application adapter]', () => {
  const sources = fixture('source-access');
  const initial = sources.snapshot('A');
  assert.throws(() => sources.snapshot('B'), { code: 'SOURCE_EXCLUDED' });
  sources.correct('A', CORRECTED_A);
  assert.throws(() => sources.validateSnapshot(initial), { code: 'SOURCE_CHANGED' });
  assert.equal(sources.snapshot('A').text, CORRECTED_A);
  assert.deepEqual(sources.revisions('A').map(row => row.text), [FICTIONAL_A, CORRECTED_A]);
  sources.revoke('A');
  assert.throws(() => sources.snapshot('A'), { code: 'SOURCE_EXCLUDED' });
  assert.deepEqual(sources.revisions('A').map(row => row.text), [FICTIONAL_A, CORRECTED_A]);
  record('adapter-pass', 'source-access', { excluded: ['A', 'B'], revisions: sources.revisions('A'), originalVersion: initial.version });
  sources.close();
});

test('actual memory capture accepts a quoted fictional preference, never sees B [upstream + mayCapture]', async () => {
  const sources = fixture('memory-allowed');
  const { upkeep, prompts } = memoryFixture('allowed-bot', sources, async () => modelAnswer(FICTIONAL_A));
  const report = await upkeep.capture(batch('allowed-bot', sources.snapshot('A').text));
  assert.equal(report.added, 1);
  assert.match(loadMemory('allowed-bot').text, /轻音乐/);
  assert.ok(prompts.every(prompt => !prompt.includes(FICTIONAL_B)));
  record('upstream-pass', 'memory-allowed', { report, prompts });
  upkeep.stop(); sources.close();
});

test('queued capture rechecks a source revoked before dispatch [upstream]', async () => {
  const sources = fixture('memory-queued');
  const { upkeep, prompts } = memoryFixture('queued-bot', sources, async () => modelAnswer(FICTIONAL_A));
  upkeep.pause();
  const result = upkeep.capture(batch('queued-bot', FICTIONAL_A));
  sources.revoke('A'); upkeep.resume();
  const report = await result;
  assert.equal(report.added, 0); assert.equal(prompts.length, 0);
  record('upstream-pass', 'memory-queued-revoke', report);
  upkeep.stop(); sources.close();
});

test('source correction captures the new words but does not retire the old memory automatically [upstream gap]', async () => {
  const sources = fixture('memory-correction'); let answer = FICTIONAL_A;
  const { upkeep } = memoryFixture('correction-bot', sources, async () => modelAnswer(answer));
  assert.equal((await upkeep.capture(batch('correction-bot', sources.snapshot('A').text))).added, 1);
  sources.correct('A', CORRECTED_A); answer = CORRECTED_A;
  const corrected = batch('correction-bot', sources.snapshot('A').text);
  corrected.turns[0].turnId = 'correction-bot-turn-2';
  assert.equal((await upkeep.capture(corrected)).added, 1);
  const remembered = loadMemory('correction-bot').text;
  assert.match(remembered, /自然声音/); assert.match(remembered, /轻音乐/);
  record('gap', 'correction-leaves-old-memory', { remembered, sourceVersion: sources.snapshot('A').version });
  upkeep.stop(); sources.close();
});

test('dream needs its own conversation filter; mayCapture does not filter its input [host-port gap]', async () => {
  const sources = fixture('dream-access'); let captureChecks = 0;
  const { upkeep, prompts } = memoryFixture('dream-bot', sources, async () => JSON.stringify({ learned: [], outdated: [], ideas: [] }), {
    mayCapture: () => { captureChecks += 1; return false; },
    conversations: () => [
      { threadId: 'A', lines: [{ by: 'person', text: FICTIONAL_A }] },
      { threadId: 'B', lines: [{ by: 'person', text: FICTIONAL_B }] },
    ],
  });
  const report = await upkeep.dream('dream-bot');
  assert.equal(prompts.length, 1); assert.ok(prompts[0].includes(FICTIONAL_B)); assert.equal(captureChecks, 0);
  record('gap', 'dream-conversation-authority', { report, captureChecks, excludedBReachedModel: true });
  upkeep.stop(); sources.close();
});

test('capture checks permission after the mock model returns [upstream]', async () => {
  const sources = fixture('memory-inflight');
  const started = deferred(); const answer = deferred();
  const { upkeep } = memoryFixture('inflight-bot', sources, async () => { started.resolve(); return answer.promise; });
  const pending = upkeep.capture(batch('inflight-bot', FICTIONAL_A));
  await started.promise; sources.revoke('A'); answer.resolve(modelAnswer(FICTIONAL_A));
  const report = await pending;
  assert.equal(report.added, 0);
  assert.equal(loadMemory('inflight-bot'), null);
  record('upstream-pass', 'memory-inflight-revoke', report);
  upkeep.stop(); sources.close();
});

test('missing mayCapture accepts an excluded source [upstream gap reproduced]', async () => {
  const sources = fixture('memory-default'); sources.revoke('A');
  const { upkeep } = memoryFixture('default-bot', sources, async () => modelAnswer(FICTIONAL_A), { mayCapture: undefined });
  const report = await upkeep.capture(batch('default-bot', FICTIONAL_A));
  assert.equal(report.added, 1);
  record('gap', 'optional-mayCapture', { report, observed: 'Excluded A was captured when the host port was omitted' });
  upkeep.stop(); sources.close();
});

test('upstream pending capture survives a real process restart, then honors revocation', () => {
  const saved = worker('memory-pending', 'memory-restart');
  assert.equal(saved.status, 0, saved.stderr);
  const recovered = worker('memory-recover', 'memory-restart');
  assert.equal(recovered.status, 0, recovered.stderr);
  const rows = fs.readFileSync(path.join(runDir, 'observations.ndjson'), 'utf8').trim().split('\n').map(line => JSON.parse(line));
  assert.equal(rows.find(row => row.kind === 'pending-recovered')?.detail.modelCalls, 0);
  record('upstream-pass', 'memory-restart-revoke', { freshProcesses: 2, modelCalls: 0 });
});

test('notes forgetting removes MEMORY/topic/archive but leaves logs searchable [upstream gap reproduced]', () => {
  const bot = 'forget-bot'; const marker = 'SYNTHETIC_OLD_PREFERENCE_轻音乐';
  ensureWorkspace(bot);
  writeMemoryFile(bot, `# Memory\n\n- ${marker}\n`);
  writeMemoryTopic(bot, 'music.md', `# Music\n\n- ${marker}\n`);
  writeMemoryTopic(bot, 'archive.md', `# Archive\n\n- ${marker}\n`);
  writeMemoryLog(bot, '2026-11-11.md', `# Synthetic history\n\n${marker}\n`);
  const removed = forgetInNotes(bot, passageMatcher(marker));
  assert.equal(removed.length, 3);
  assert.doesNotMatch(loadMemory(bot).text, /SYNTHETIC_OLD/);
  const hits = searchMemoryFiles(bot, marker);
  assert.ok(hits.some(hit => hit.file.startsWith('memory/log/')));
  record('gap', 'logs-after-forget', { removed, hits });
});

test('journal undo can restore forgotten content; source authority must guard future reads [upstream gap + adapter]', async () => {
  const bot = 'undo-bot'; const sources = fixture('journal-undo'); const text = 'SYNTHETIC_UNDO_轻音乐';
  ensureWorkspace(bot); writeMemoryFile(bot, `# Memory\n\n- ${text}\n`);
  journalMemoryWrite(bot, 'MEMORY.md', '# Memory\n', { actor: 'person', via: 'synthetic-forget' });
  rememberForgotten(text, passageMatcher(text)); sources.revoke('A');
  await flushMemoryJournal(bot);
  const row = readMemoryJournal(bot).find(entry => entry.via === 'synthetic-forget');
  assert.ok(row?.canRevert);
  const reverted = revertMemoryChange(bot, row.id);
  assert.equal(reverted.ok, true); assert.ok(loadMemory(bot).text.includes(text)); assert.equal(isForgotten(text), true);
  assert.throws(() => sources.snapshot('A'), { code: 'SOURCE_EXCLUDED' });
  record('gap', 'undo-after-forget', { journalId: row.id, reverted: reverted.ok, tombstoneRetained: isForgotten(text) });
  sources.close();
});

test('forget without AboutMe removes notes but leaves no forgotten marker [upstream branch]', () => {
  const bot = 'forget-no-profile-bot'; const text = 'SYNTHETIC_NO_PROFILE_偏好';
  ensureWorkspace(bot); writeMemoryFile(bot, `# Memory\n\n- ${text}\n`);
  const result = botMemoryUpdate(bot, { action: 'forget', oldText: text }, { source: 'synthetic owner', aboutMe: null });
  assert.equal(result.ok, true); assert.ok(result.forgotten.includes(text)); assert.equal(isForgotten(text), false);
  record('gap', 'forget-without-profile', { result, tombstone: isForgotten(text) });
});

test('same request/payload returns one receipt; different payload conflicts [application receiver]', () => {
  const receiver = fixture('receiver');
  const original = receiver.write('receiver-operation-1', { text: 'synthetic' });
  const repeated = receiver.write('receiver-operation-1', { text: 'synthetic' });
  assert.equal(original.objectId, repeated.objectId); assert.equal(repeated.replayed, true);
  assert.throws(() => receiver.write('receiver-operation-1', { text: 'changed' }), { code: 'OPERATION_CONFLICT' });
  assert.equal(receiver.effects('receiver-operation-1').length, 1);
  record('adapter-pass', 'receiver', { original, repeated, effects: receiver.effects('receiver-operation-1'), requests: receiver.requests('receiver-operation-1') });
  receiver.close();
});

for (const protection of ['naive', 'protected']) {
  test(`write committed then SIGKILL before runtime receipt; restart with stub-beta [${protection}]`, () => {
    const name = `crash-${protection}`;
    const crashed = worker('write-crash', name, protection, 'stub-alpha');
    assert.equal(crashed.signal, 'SIGKILL', crashed.stderr);
    const recovered = worker('write-recover', name, protection, 'stub-beta');
    assert.equal(recovered.status, 0, recovered.stderr);
    const receiver = fixture(name); const effects = receiver.effects(`${name}-stable-operation`);
    assert.equal(effects.length, protection === 'protected' ? 1 : 2);
    if (protection === 'protected') assert.deepEqual(receiver.requests(`${name}-stable-operation`), ['query-original', 'write', 'query-original']);
    record(protection === 'protected' ? 'adapter-pass' : 'gap', `lost-receipt-${protection}`, { effects, stableOperationId: `${name}-stable-operation`, models: ['stub-alpha', 'stub-beta'] });
    receiver.close();
  });
}

test('input SendSequencer coalesces in-flight work and checks accepted payload conflicts [upstream]', async () => {
  const sequence = new SendSequencer(); const answer = deferred(); let count = 0;
  const work = () => { count += 1; return answer.promise; };
  const first = sequence.run('synthetic-send-id', sendFingerprint('same'), work);
  const repeated = sequence.run('synthetic-send-id', sendFingerprint('same'), work);
  await assert.rejects(sequence.run('synthetic-send-id', sendFingerprint('different'), work), /already belongs/);
  answer.resolve({ messageId: 'synthetic-message' });
  assert.deepEqual(await first, await repeated); assert.equal(count, 1);
  const messages = [{ sendId: 'synthetic-send-id', role: 'user', kind: 'text', text: 'same' }];
  assert.equal(acceptedSendMatch(messages, 'synthetic-send-id', 'same').kind, 'match');
  assert.equal(acceptedSendMatch(messages, 'synthetic-send-id', 'different').kind, 'conflict');
  record('upstream-pass', 'input-dedupe', { executed: count, boundary: 'input acceptance, not action receiver' });
});

test('runtime parks for a person, restores that wait, then answers without duplicate dispatch [upstream]', async () => {
  let calls = 0;
  const first = runtimeFixture('waiting', { run: async () => { calls += 1; return { kind: 'needs_input', question: 'synthetic approval?' }; } });
  first.runtime.open(); const assignment = enqueue(first.runtime, 'waiting'); first.runtime.tick();
  await until(() => first.store.get(assignment.id)?.status === 'needs_input', 'waiting for person'); first.close();
  const second = runtimeFixture('waiting', { run: async () => { calls += 1; return { kind: 'completed', text: 'person answered' }; } });
  second.runtime.open(); second.runtime.tick();
  assert.equal(calls, 1); assert.equal(second.store.get(assignment.id).status, 'needs_input');
  assert.equal(second.runtime.answer(assignment.id, 'continue'), true); second.runtime.tick();
  await until(() => second.store.get(assignment.id)?.status === 'completed', 'answer completion');
  assert.equal(calls, 2);
  record('upstream-pass', 'waiting-restart-answer', { calls, events: second.store.events(assignment.id) }); second.close();
});

test('cancelled queued task never starts; disconnect refuses new dispatch [upstream + host validation]', async () => {
  let calls = 0;
  const host = runtimeFixture('cancel', { canStart: () => false, run: async () => { calls += 1; return { kind: 'completed', text: 'unexpected' }; } });
  host.runtime.open(); const stopped = enqueue(host.runtime, 'cancelled'); host.runtime.cancel(stopped.id); host.runner.canStart = () => true; host.runtime.tick();
  assert.equal(host.store.get(stopped.id).status, 'cancelled'); assert.equal(calls, 0);
  host.runner.validate = () => 'synthetic provider disconnected';
  const rejected = host.runtime.enqueue({ origin: { kind: 'person', source: 'chat' }, requester: { kind: 'external_runtime', runId: 'disconnected' }, assignee: { botId: 'synthetic-bot', destination: { kind: 'work_thread', threadId: 'disconnected' } }, brief: 'disconnected', levels: { own: 'ask' } });
  assert.equal(rejected.ok, false); assert.match(rejected.reason, /disconnected/);
  record('upstream-pass', 'cancel-and-disconnect', { cancelled: host.store.get(stopped.id), refused: rejected }); host.close();
});

test('running cancellation aborts and ignores a late model result [upstream]', async () => {
  const pending = deferred(); let signal;
  const host = runtimeFixture('running-cancel', { run: async (_assignment, _input, abortSignal) => { signal = abortSignal; return pending.promise; } });
  host.runtime.open(); const assignment = enqueue(host.runtime, 'running-cancel'); host.runtime.tick();
  await until(() => Boolean(signal), 'running model'); host.runtime.cancel(assignment.id);
  assert.equal(signal.aborted, true); pending.resolve({ kind: 'completed', text: 'too late' });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(host.store.get(assignment.id).status, 'cancelled');
  record('upstream-pass', 'cancel-running', { status: host.store.get(assignment.id).status, aborted: signal.aborted }); host.close();
});

test('approval gate denies on disconnect and timeout, cannot resolve twice [upstream]', async () => {
  const controller = new AbortController(); const cards = []; const resolved = [];
  const gate = createChatToolApproval({ signal: controller.signal, open: card => cards.push(card), resolved: (...args) => resolved.push(args), openQuestion: () => {}, resolvedQuestion: () => {}, timeoutMs: 50 });
  const approval = gate.ask('synthetic-write', 'synthetic only'); controller.abort();
  assert.equal(await approval, false); assert.equal(resolved.length, 1);
  const timeout = createChatToolApproval({ signal: new AbortController().signal, open: () => {}, resolved: (...args) => resolved.push(args), openQuestion: () => {}, resolvedQuestion: () => {}, timeoutMs: 5 });
  assert.equal(await timeout.ask('synthetic-write', 'timeout'), false);
  record('upstream-pass', 'approval-disconnect', { cards: cards.length, resolved: resolved.map(row => ({ allowed: row[1], source: row[2] })) });
});

test('once/periodic due calculation exposes stored overdue time; waiting/cancel lifecycle uses real runtime', () => {
  const due = Date.parse('2026-11-11T12:00:00Z'); const recoveredAt = due + 3_600_000;
  assert.equal(nextOccurrence({ type: 'once', at: due }, due - 1), due);
  assert.equal(nextOccurrence({ type: 'once', at: due }, recoveredAt), null);
  const storedOnce = { enabled: true, nextRunAt: due };
  assert.equal(nextDueOf([storedOnce], [], recoveredAt), due);
  const periodic = { type: 'interval', everyMinutes: 60, anchorAt: due };
  assert.equal(nextOccurrence(periodic, recoveredAt), due + 7_200_000);
  record('component-pass', 'schedule-overdue', { due, recoveredAt, latenessMs: recoveredAt - due, nextPeriodic: nextOccurrence(periodic, recoveredAt), limitation: 'This case exercises pure functions; RoutineManager is exercised separately.' });
});

for (const scheduleType of ['once', 'interval']) {
  const schedule = at => scheduleType === 'once' ? { type: 'once', at } : { type: 'interval', everyMinutes: 60, anchorAt: at };
  const create = host => host.manager.create({ name: 'Synthetic scheduled task', botId: 'synthetic-bot', prompt: 'synthetic task only', schedule: schedule(host.now.value + 60_000) });

  test(`RoutineManager ${scheduleType}: fresh process retries a waiting run rather than restoring its question [observed gap]`, () => {
    const name = `routine-process-${scheduleType}`;
    const saved = worker('routine-wait', name, scheduleType);
    assert.equal(saved.status, 0, saved.stderr);
    const recovered = worker('routine-recover', name, scheduleType);
    assert.equal(recovered.status, 0, recovered.stderr);
    const rows = fs.readFileSync(path.join(runDir, 'observations.ndjson'), 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const before = rows.find(row => row.kind === 'routine-wait-saved' && row.scenario === name);
    const afterRestart = rows.find(row => row.kind === 'routine-wait-recovered' && row.scenario === name);
    assert.equal(before.detail.run.status, 'waiting'); assert.equal(afterRestart.detail.restoredQuestion, false);
    record('gap', `routine-${scheduleType}-waiting-restart`, { freshProcesses: 2, before: before.detail, after: afterRestart.detail });
  });

  test(`RoutineManager ${scheduleType}: wait, cancel, reject late completion [upstream]`, async () => {
    const host = routineFixture(`schedule-${scheduleType}-wait`);
    try {
      create(host); host.now.value += 60_000; await host.manager.tick();
      assert.equal(host.dispatched.length, 1);
      const run = host.manager.listRuns()[0]; assert.equal(run.status, 'running');
      host.manager.handleRuntimeEvent({ type: 'request.opened', threadId: run.threadId, requestId: 'synthetic-ask', requestType: 'question', tool: '', summary: '请选择虚构结果', questions: [{ question: '请选择虚构结果' }] });
      assert.equal(host.manager.listRuns()[0].status, 'waiting');
      const cancelled = await host.manager.cancelRun(run.id, 'synthetic owner cancelled');
      assert.equal(cancelled.status, 'cancelled'); assert.deepEqual(host.interrupted, [run.threadId]);
      assert.equal(host.manager.handleRuntimeEvent({ type: 'turn.completed', threadId: run.threadId, ok: true }), null);
      assert.equal(host.manager.listRuns()[0].status, 'cancelled');
      record('upstream-pass', `routine-${scheduleType}-wait-cancel`, { dispatched: host.dispatched.length, run: host.manager.listRuns()[0] });
    } finally { host.close(); }
  });

  test(`RoutineManager ${scheduleType}: disconnect leaves a durable queue, then dispatches once [host availability]`, async () => {
    let connected = false;
    const host = routineFixture(`schedule-${scheduleType}-disconnect`, { botState: () => connected ? 'ready' : 'busy' });
    try {
      create(host); host.now.value += 60_000; await host.manager.tick();
      assert.equal(host.dispatched.length, 0); assert.equal(host.manager.listRuns()[0].status, 'queued');
      host.manager.close();
      connected = true;
      const restored = routineFixture(`schedule-${scheduleType}-disconnect`, { botState: () => connected ? 'ready' : 'busy' }, host.now);
      try {
        await restored.manager.tick(); assert.equal(restored.dispatched.length, 1);
        const run = restored.manager.listRuns()[0];
        restored.manager.handleRuntimeEvent({ type: 'turn.completed', threadId: run.threadId, ok: true });
        await restored.manager.tick(); assert.equal(restored.dispatched.length, 1);
        assert.equal(restored.manager.listRuns()[0].status, 'completed');
        record('upstream-pass', `routine-${scheduleType}-disconnect`, { persistedQueue: true, reopenedInSameProcess: true, runs: restored.manager.listRuns() });
      } finally { restored.close(); }
    } finally { host.close(); }
  });

  test(`RoutineManager ${scheduleType}: over 12h late produces a missed receipt [injected clock]`, async () => {
    const host = routineFixture(`schedule-${scheduleType}-late`);
    try {
      const routine = create(host); host.now.value += 13 * 3_600_000; await host.manager.tick();
      assert.equal(host.dispatched.length, 0); assert.equal(host.manager.listRuns()[0].status, 'missed');
      assert.match(host.manager.listRuns()[0].error, /12 hours/);
      const current = host.manager.listRoutines().find(row => row.id === routine.id);
      assert.ok(current.nextRunAt === null || current.nextRunAt > host.now.value);
      record('upstream-pass', `routine-${scheduleType}-late`, { runs: host.manager.listRuns(), nextRunAt: current.nextRunAt, injectedHours: 13 });
    } finally { host.close(); }
  });
}

test('recurring RoutineManager supersedes an old unanswered wait on the next occurrence [policy difference]', async () => {
  const host = routineFixture('routine-periodic-wait-policy');
  try {
    const at = host.now.value + 60_000;
    host.manager.create({ name: 'Synthetic recurring task', botId: 'synthetic-bot', prompt: 'synthetic task only', schedule: { type: 'interval', everyMinutes: 60, anchorAt: at } });
    host.now.value = at; await host.manager.tick(); const first = host.manager.listRuns()[0];
    host.manager.handleRuntimeEvent({ type: 'request.opened', threadId: first.threadId, requestId: 'old-ask', requestType: 'question', tool: '', summary: 'synthetic question', questions: [{ question: 'synthetic' }] });
    host.now.value += 3_600_000; await host.manager.tick();
    const previous = host.manager.listRuns().find(run => run.id === first.id);
    assert.equal(previous.status, 'cancelled'); assert.match(previous.error, /next scheduled run/); assert.equal(host.dispatched.length, 2);
    record('policy-difference', 'routine-periodic-wait-superseded', { previous, dispatches: host.dispatched.length });
    for (const run of host.manager.listRuns().filter(run => run.status === 'running')) await host.manager.cancelRun(run.id, 'synthetic cleanup');
  } finally { host.close(); }
});
