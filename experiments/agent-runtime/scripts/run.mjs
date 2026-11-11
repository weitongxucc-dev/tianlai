import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

if (Number(process.versions.node.split('.')[0]) < 24) throw new Error(`Node >=24 required; selected ${process.version}`);
const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.resolve(experiment, '../../output/development/agent-runtime');
const runId = new Date().toISOString().replace(/[:.]/g, '-');
const runDir = path.join(output, 'runs', runId);
fs.mkdirSync(path.join(runDir, 'data'), { recursive: true });
const env = {
  PATH: process.env.PATH, TMPDIR: process.env.TMPDIR, TZ: 'Asia/Singapore',
  OMB_DATA_DIR: path.join(runDir, 'data'), EXPERIMENT_RUN_DIR: runDir,
};
const args = ['--experimental-transform-types', '--test', '--test-concurrency=1', '--test-reporter=tap', 'test/experiment.test.mjs'];
const result = spawnSync(process.execPath, args, { cwd: experiment, env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, timeout: 120_000 });
fs.writeFileSync(path.join(runDir, 'test-output.tap'), result.stdout ?? '');
fs.writeFileSync(path.join(runDir, 'stderr.log'), result.stderr ?? '');
const summary = { runId, node: process.version, execPath: process.execPath,
  command: [process.execPath, ...args], exitCode: result.status, signal: result.signal, error: result.error?.message,
  runDir, upstreamCommit: '7776162947298b73a9390fc2b75fdd24cb9087c4',
  model: 'deterministic stub only', clock: 'injected fixed clock', targetDevice: false };
fs.writeFileSync(path.join(runDir, 'run.json'), JSON.stringify(summary, null, 2) + '\n');
fs.writeFileSync(path.join(output, 'latest-run.json'), JSON.stringify(summary, null, 2) + '\n');
process.stdout.write(result.stdout ?? '');
process.stderr.write(result.stderr ?? '');
console.log(JSON.stringify(summary));
process.exitCode = result.status ?? 1;
