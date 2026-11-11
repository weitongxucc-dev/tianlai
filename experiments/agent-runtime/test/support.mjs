import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Runtime } from '../.cache/runnable/server/runtime/runtime.ts';
import { openRuntimeStore } from '../.cache/runnable/server/runtime/store.ts';
import { createMemoryUpkeep } from '../.cache/runnable/server/memory-upkeep.ts';
import { RoutineManager } from '../.cache/runnable/server/routines.ts';
import { FixtureStore } from '../src/fixture-store.mjs';

export const runDir = process.env.EXPERIMENT_RUN_DIR;
if (!runDir || !process.env.OMB_DATA_DIR) throw new Error('Use npm test to select an isolated run');
export const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function record(kind, scenario, detail) {
  fs.appendFileSync(path.join(runDir, 'observations.ndjson'), JSON.stringify({ kind, scenario, detail }) + '\n');
}

export async function until(check, description) {
  for (let attempt = 0; attempt < 200; attempt += 1) {
    if (check()) return;
    await new Promise(resolve => setImmediate(resolve));
  }
  throw new Error(`Did not settle: ${description}`);
}

export function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
}

export function fixture(name) {
  const store = new FixtureStore(path.join(runDir, `${name}.sqlite`));
  store.seed();
  return store;
}

export function runtimeFixture(name, overrides = {}, now = { value: Date.parse('2026-11-11T12:00:00Z') }) {
  const store = openRuntimeStore(path.join(runDir, `${name}-runtime.sqlite`));
  const events = [];
  const runner = {
    validate: () => undefined, canStart: () => true,
    run: async () => ({ kind: 'completed', text: 'synthetic complete' }),
    park: (assignment, question, restored) => events.push({ type: 'park', id: assignment.id, question, restored }),
    report: assignment => events.push({ type: 'report', id: assignment.id, status: assignment.status }),
    changed: () => {}, names: () => ({ requester: 'synthetic owner', assignee: 'stub model' }),
    ...overrides,
  };
  const runtime = new Runtime(store, runner, {
    clock: { now: () => now.value, monotonic: () => now.value },
    log: line => record('upstream-log', name, line),
  });
  return { runtime, store, runner, events, now, close() { runtime.close(); store.close(); } };
}

export function enqueue(runtime, brief = 'synthetic task', origin = { kind: 'person', source: 'chat' }) {
  const result = runtime.enqueue({ origin,
    requester: { kind: 'external_runtime', runId: `request-${brief}` },
    assignee: { botId: 'synthetic-bot', destination: { kind: 'work_thread', threadId: `thread-${brief}` } },
    brief, levels: { own: 'ask' }, reply: 'poll',
  });
  if (!result.ok) throw new Error(result.reason);
  return result.assignment;
}

export function memoryFixture(botId, sourceStore, generateText, extra = {}) {
  const bot = { id: botId, name: '虚构测试助手' };
  const prompts = [];
  const upkeep = createMemoryUpkeep({
    bots: () => [bot], bot: id => id === botId ? bot : undefined,
    engine: () => ({ generateText: async (...args) => { prompts.push(args[0]); return generateText(...args); } }),
    busy: () => false, addToAboutMe: () => 0, sourceLabel: () => 'synthetic source A',
    mayCapture: (_bot, thread) => sourceStore.permitted(thread),
    quietMs: () => 0, tidyHour: () => 23, now: () => new Date('2026-11-11T12:00:00Z'),
    ...extra,
  });
  return { upkeep, prompts };
}

export function batch(botId, text) {
  return { botId, threadId: 'A', turns: [{ person: text, bot: '好的。', turnId: `${botId}-turn`, owner: true }] };
}

export const modelAnswer = (text, evidence = text) => JSON.stringify([{ kind: 'preference', text, evidence, aboutUser: true, confidence: 0.99, from: 1 }]);

export function routineFixture(name, overrides = {}, now = { value: Date.parse('2026-11-11T12:00:00Z') }) {
  const dispatched = [];
  const interrupted = [];
  let sequence = 0;
  const manager = new RoutineManager({
    file: path.join(runDir, `${name}-routines.json`), now: () => now.value,
    botState: () => 'ready', createTask: () => ({ threadId: `${name}-thread-${++sequence}` }),
    startTurn: async (...args) => { dispatched.push({ botId: args[0], threadId: args[1], prompt: args[2], trigger: args[4] }); },
    interruptTurn: async (_botId, threadId) => { interrupted.push(threadId); },
    ...overrides,
  });
  return { manager, now, dispatched, interrupted, close: () => manager.close() };
}
