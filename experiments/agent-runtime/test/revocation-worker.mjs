import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { withSources, guardedWrite } from '../src/source-authority.mjs';
import { workspaceDir } from '../.cache/guarded/server/workspace.ts';
import { memory, store, captureBatch, observe, context, source } from './revocation-support.mjs';

const [mode, name] = process.argv.slice(2);
if (mode === 'pending') {
  source(name, `这是虚构资料。${name} 喜欢轻音乐。`);
  const { upkeep } = memory(name);
  upkeep.pause(); const batch = captureBatch(name, name);
  upkeep.noteTurn(name, name, batch.turns[0]); upkeep.stop();
  observe(name, { mode, sourceRef: batch.turns[0].sourceRef });
} else if (mode === 'restore-revoked' || mode === 'restore-corrected') {
  if (mode === 'restore-revoked') store.revoke(name);
  else store.correct(name, '这是虚构资料。现在喜欢自然声音。');
  const { upkeep, prompts } = memory(name);
  upkeep.start(); upkeep.flushThread(name); await upkeep.idle(); upkeep.stop();
  assert.equal(prompts.length, 0); observe(name, { mode, modelCalls: prompts.length });
} else if (mode === 'revoke-only') {
  store.revoke(name);
} else if (mode === 'crash-write') {
  const ref = source(name, '这是虚构资料。故障写入。');
  const resource = path.join(workspaceDir(name), 'MEMORY.md');
  fs.mkdirSync(path.dirname(resource), { recursive: true });
  withSources([ref], () => guardedWrite(resource, '# Memory\nSYNTHETIC_CRASH_轻音乐\n', () => {
    fs.writeFileSync(resource, '# Memory\nSYNTHETIC_CRASH_轻音乐\n');
    process.kill(process.pid, 'SIGKILL');
  }));
} else if (mode === 'check-context' || mode === 'check-crash-context') {
  const result = context(name, '轻音乐');
  assert.ok(!JSON.stringify(result).includes(mode === 'check-crash-context' ? 'SYNTHETIC_CRASH' : '轻音乐'));
  observe(name, { mode, context: result });
} else throw new Error(`Unknown revocation worker mode ${mode}`);
