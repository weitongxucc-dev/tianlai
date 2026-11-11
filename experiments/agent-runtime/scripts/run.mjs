import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';

if (Number(process.versions.node.split('.')[0]) < 24) throw new Error(`Node >=24 required; selected ${process.version}`);
const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const revocation = process.argv.includes('--revocation');
const baselineRegression = process.argv.includes('--baseline-regression');
const output = path.resolve(experiment, '../../output/development/agent-runtime', revocation ? 'revocation' : baselineRegression ? 'revocation/baseline-regression' : '.');
if (revocation) {
  const verification = spawnSync(process.execPath, ['scripts/prepare-revocation.mjs', '--verify'], { cwd: experiment, encoding: 'utf8' });
  if (verification.status !== 0) throw new Error(verification.stderr || 'Guarded source verification failed');
}
const runInputs = revocation ? ['src/source-authority.mjs', 'src/fixture-store.mjs', 'test/revocation.test.mjs', 'test/revocation-support.mjs', 'test/revocation-worker.mjs', 'adapters/revocation/source-authority.patch', 'upstream-lock.json', 'revocation-upstream-lock.json', 'package-lock.json', 'scripts/run.mjs', 'scripts/prepare-revocation.mjs'] : [];
const inputHashes = Object.fromEntries(runInputs.map(file => [file, createHash('sha256').update(fs.readFileSync(path.join(experiment, file))).digest('hex')]));
const runId = new Date().toISOString().replace(/[:.]/g, '-');
const runDir = path.join(output, 'runs', runId);
fs.mkdirSync(path.join(runDir, 'data'), { recursive: true });
const env = {
  PATH: process.env.PATH, TMPDIR: process.env.TMPDIR, TZ: 'Asia/Singapore',
  OMB_DATA_DIR: path.join(runDir, 'data'), EXPERIMENT_RUN_DIR: runDir,
};
const args = ['--experimental-transform-types', '--test', '--test-concurrency=1', '--test-reporter=tap', revocation ? 'test/revocation.test.mjs' : 'test/experiment.test.mjs'];
const result = spawnSync(process.execPath, args, { cwd: experiment, env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, timeout: 120_000 });
fs.writeFileSync(path.join(runDir, 'test-output.tap'), result.stdout ?? '');
fs.writeFileSync(path.join(runDir, 'stderr.log'), result.stderr ?? '');
const summary = { runId, node: process.version, execPath: process.execPath,
  command: [process.execPath, ...args], exitCode: result.status, signal: result.signal, error: result.error?.message,
  runDir, inputHashes, upstreamCommit: '7776162947298b73a9390fc2b75fdd24cb9087c4',
  model: 'deterministic stub only', clock: 'injected fixed clock', targetDevice: false };
fs.writeFileSync(path.join(runDir, 'run.json'), JSON.stringify(summary, null, 2) + '\n');
fs.writeFileSync(path.join(output, 'latest-run.json'), JSON.stringify(summary, null, 2) + '\n');
process.stdout.write(result.stdout ?? '');
process.stderr.write(result.stderr ?? '');
console.log(JSON.stringify(summary));
process.exitCode = result.status ?? 1;
