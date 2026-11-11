import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const baselineOutput = path.resolve(experiment, '../../output/development/agent-runtime');
const output = path.join(baselineOutput, 'revocation');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
execFileSync(process.execPath, ['scripts/prepare-revocation.mjs', '--verify'], { cwd: experiment, stdio: 'pipe' });
const run = read(path.join(output, 'latest-run.json'));
const regression = read(path.join(output, 'baseline-regression/latest-run.json'));
function checkRun(receipt, count) {
  assert.equal(receipt.exitCode, 0);
  const tap = fs.readFileSync(path.join(receipt.runDir, 'test-output.tap'), 'utf8');
  for (const [key, value] of Object.entries({ tests: count, pass: count, fail: 0, skipped: 0, cancelled: 0 })) assert.match(tap, new RegExp(`# ${key} ${value}\\n`));
}
checkRun(run, 14); checkRun(regression, 29);
assert.ok(Object.keys(run.inputHashes).length > 0);
for (const [file, digest] of Object.entries(run.inputHashes)) assert.equal(hash(path.join(experiment, file)), digest, `Stale test receipt: ${file}`);
const baseline = read(path.join(baselineOutput, 'acceptance.json'));
assert.equal(baseline.gateStatus, 'blocked'); assert.equal(baseline.gaps.length, 9);
const preservation = read(path.join(output, 'baseline-preservation.json'));
for (const [file, digest] of Object.entries(preservation.hashes)) assert.equal(hash(path.join(baselineOutput, file)), digest, `Original receipt changed: ${file}`);
const source = read(path.join(output, 'source-verification.json'));
assert.equal(source.originalFiles, 97); assert.equal(source.passed, true); assert.equal(source.enterpriseFiles, 0);
assert.equal(source.patchSha256, run.inputHashes['adapters/revocation/source-authority.patch']);
const observations = fs.readFileSync(path.join(run.runDir, 'revocation-observations.ndjson'), 'utf8').trim().split('\n').map(JSON.parse);
const scenario = name => { const found = observations.find(row => row.scenario === name); assert.ok(found, name); return found.detail; };
for (const name of ['all-consumers-revoked', 'correction', 'queued-and-unknown', 'inflight-capture', 'restore-revoked', 'restore-corrected', 'dream', 'undo', 'prompt-send-race', 'inherited-dependency', 'allowed-again', 'unknown-undo', 'file-provenance-crash', 'legacy-unknown']) scenario(name);
assert.equal(scenario('prompt-send-race').modelCalls, 0);
assert.equal(scenario('file-provenance-crash').signal, 'SIGKILL');
assert.equal(scenario('inflight-capture').invalidResultPersisted, false);
const failures = read(path.join(output, 'first-failures.json')); assert.equal(failures.firstFailedRun, '2026-11-11T13-02-11-878Z');
const result = { checkedAt: new Date().toISOString(), runId: run.runId, adapterTests: 14, baselineRegressionTests: 29,
  adapterGateStatus: 'passed-for-covered-isolated-paths', originalGateStatus: baseline.gateStatus,
  endToEndProductAccepted: false, originalReceiptsPreserved: true, upstreamCommit: run.upstreamCommit,
  artifacts: Object.fromEntries(['test-output.tap', 'revocation-observations.ndjson', 'authority-events.json', 'run.json'].map(file => [file, hash(path.join(run.runDir, file))])),
  remainingBlocked: ['production record receiver transaction and receipt query', 'single recovery owner and persisted questions/answers', 'full server/model-driver assembly', 'real model and Chinese quality', 'multi-turn Dream mapping', 'cross-day hosting and Android background behavior'],
  limitations: ['conservative file-level provenance', 'dispatch port admission is the send boundary', 'file/provenance crash can withhold content; not a cross-media atomic transaction', 'isolated tidy without source scope is blocked'] };
fs.writeFileSync(path.join(output, 'acceptance.json'), JSON.stringify(result, null, 2) + '\n');
fs.writeFileSync(path.join(run.runDir, 'acceptance.json'), JSON.stringify(result, null, 2) + '\n');
console.log(JSON.stringify(result, null, 2));
