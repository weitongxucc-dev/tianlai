import fs from 'node:fs';
import path from 'node:path';
import { runtimeFixture, enqueue, fixture, record, until, memoryFixture, batch, modelAnswer, routineFixture } from './support.mjs';
import { FICTIONAL_A } from '../src/fixture-store.mjs';

const [mode, name, protection = 'protected', model = 'stub-alpha'] = process.argv.slice(2);
if (mode === 'write-crash' || mode === 'write-recover') {
  const receiver = fixture(name);
  const operationId = `${name}-stable-operation`;
  const host = runtimeFixture(name, {
    outward: () => [],
    run: async (assignment, input) => {
      record('execution', name, { model, turn: input.turn, assignment: assignment.id, operationId });
      const result = protection === 'protected' ? receiver.write(operationId, { source: 'synthetic-A', text: 'synthetic card' })
        : receiver.naiveWrite(operationId, { source: 'synthetic-A', text: 'synthetic card' });
      if (mode === 'write-crash') {
        fs.writeFileSync(path.join(process.env.EXPERIMENT_RUN_DIR, `${name}-crash-receipt.json`), JSON.stringify(result, null, 2));
        process.kill(process.pid, 'SIGKILL');
      }
      return { kind: 'completed', text: JSON.stringify(result) };
    },
  });
  host.runtime.open();
  if (mode === 'write-crash') enqueue(host.runtime, operationId);
  host.runtime.tick();
  await until(() => host.store.all().some(row => row.status === 'completed'), 'recovered assignment');
  record('recovery', name, { effects: receiver.effects(operationId), requests: receiver.requests(operationId), assignments: host.store.all() });
  host.close(); receiver.close();
} else if (mode === 'memory-pending') {
  const sources = fixture(name);
  const { upkeep } = memoryFixture(`${name}-bot`, sources, async () => modelAnswer(FICTIONAL_A), { restoreTurn: () => null });
  upkeep.pause();
  upkeep.noteTurn(`${name}-bot`, 'A', batch(`${name}-bot`, FICTIONAL_A).turns[0]);
  upkeep.stop();
  record('pending-saved', name, { dataDir: process.env.OMB_DATA_DIR });
  sources.close();
} else if (mode === 'memory-recover') {
  const sources = fixture(name);
  sources.revoke('A');
  const { upkeep, prompts } = memoryFixture(`${name}-bot`, sources, async () => modelAnswer(FICTIONAL_A), {
    restoreTurn: () => batch(`${name}-bot`, FICTIONAL_A).turns[0],
  });
  upkeep.start(); upkeep.flushThread('A'); await upkeep.idle(); upkeep.stop();
  record('pending-recovered', name, { modelCalls: prompts.length, revoked: !sources.permitted('A') });
  if (prompts.length !== 0) throw new Error('Revoked source reached mock model after restart');
  sources.close();
} else if (mode === 'routine-wait' || mode === 'routine-recover') {
  const host = routineFixture(name);
  try {
    if (mode === 'routine-wait') {
      const at = host.now.value + 60_000;
      host.manager.create({ name: 'Synthetic follow-up', botId: 'synthetic-bot', prompt: 'synthetic task only',
        schedule: protection === 'once' ? { type: 'once', at } : { type: 'interval', everyMinutes: 60, anchorAt: at } });
      host.now.value = at; await host.manager.tick();
      const run = host.manager.listRuns()[0];
      host.manager.handleRuntimeEvent({ type: 'request.opened', threadId: run.threadId, requestId: 'pending-owner-question', requestType: 'question', tool: '', summary: 'synthetic owner question', questions: [{ question: 'synthetic question' }] });
      record('routine-wait-saved', name, { run: host.manager.listRuns()[0] });
    } else {
      const loaded = host.manager.listRuns()[0];
      if (loaded.status !== 'queued' || loaded.retried !== 'restarted' || loaded.asked !== undefined) throw new Error('Unexpected routine restart recovery');
      host.now.value = loaded.retryAt; await host.manager.tick();
      if (host.dispatched.length !== 1) throw new Error('Expected one restarted routine dispatch');
      await host.manager.cancelRun(loaded.id, 'synthetic cleanup');
      record('routine-wait-recovered', name, { loaded, dispatches: host.dispatched.length, restoredQuestion: false });
    }
  } finally { host.close(); }
} else {
  throw new Error(`Unknown worker mode ${mode}`);
}
