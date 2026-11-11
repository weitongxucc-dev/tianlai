import fs from 'node:fs';
import path from 'node:path';
import { authority, readProfile, writeProfile, guardedRead } from '../src/source-authority.mjs';
import { createMemoryUpkeep } from '../.cache/guarded/server/memory-upkeep.ts';
import { createAboutMe } from '../.cache/guarded/server/about-me.ts';
import { memorySystemPrompt, searchMemoryFiles, readMemoryText, workspaceDir } from '../.cache/guarded/server/workspace.ts';

export const runDir = process.env.EXPERIMENT_RUN_DIR;
export const store = authority();
store.seed();
export const answer = text => JSON.stringify([{ kind: 'preference', text, evidence: text, aboutUser: true, confidence: 0.99, from: 1 }]);
export const observe = (scenario, detail) => fs.appendFileSync(path.join(runDir, 'revocation-observations.ndjson'), JSON.stringify({ scenario, detail }) + '\n');
export const pending = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { resolve, promise };
};
export function source(id, text, allowed = true) {
  store.db.prepare('INSERT INTO documents VALUES(?,?,?,1)').run(id, text, Number(allowed));
  store.db.prepare('INSERT INTO document_revisions VALUES(?,1,?)').run(id, text);
  return { id, version: 1 };
}
export function captureBatch(botId, id, turnId = `${botId}-${id}`) {
  return { botId, threadId: id, turns: [store.turn(turnId, id)] };
}
export function memory(botId, generate = async prompt => answer(store.snapshot('A').text), extra = {}) {
  const prompts = [];
  const bot = { id: botId, name: '虚构来源助手' };
  const profile = createAboutMe({ read: readProfile, write: writeProfile, changed: () => {}, today: () => '2026-11-11' });
  const upkeep = createMemoryUpkeep({
    bots: () => [bot], bot: id => id === botId ? bot : undefined,
    engine: () => ({ generateText: async prompt => { prompts.push(prompt); return generate(prompt); } }),
    busy: () => false, addToAboutMe: (from, texts) => profile.learn(from, texts), sourceLabel: (_bot, thread) => `fictional ${thread}`,
    quietMs: () => 0, tidyHour: () => 23, now: () => new Date('2026-11-11T12:00:00Z'),
    restoreTurn: (_bot, _thread, id) => store.restoreTurn(id), ...extra,
  });
  return { upkeep, profile, prompts };
}
export function context(botId, query) {
  return { prompt: memorySystemPrompt(botId), profile: readProfile(), hits: searchMemoryFiles(botId, query),
    topic: (() => { try { return readMemoryText(path.join(workspaceDir(botId), 'memory', 'music.md')); } catch (error) { if (error.code === 'ENOENT') return ''; throw error; } })() };
}
export function rawProfile() {
  const file = path.join(process.env.OMB_DATA_DIR, 'about-me.md');
  return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
}
export function readUnknownProfile(text) {
  return guardedRead(path.join(process.env.OMB_DATA_DIR, 'about-me.md'), text);
}
