import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';

const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.resolve(experiment, '../../output/development/agent-runtime');
const run = JSON.parse(fs.readFileSync(path.join(output, 'latest-run.json'), 'utf8'));
assert.equal(run.exitCode, 0, 'The latest descriptive suite must finish successfully before capability acceptance');
const tap = fs.readFileSync(path.join(run.runDir, 'test-output.tap'), 'utf8');
assert.match(tap, /# fail 0\n/); assert.match(tap, /# skipped 0\n/);
const rows = fs.readFileSync(path.join(run.runDir, 'observations.ndjson'), 'utf8').trim().split('\n').map(line => JSON.parse(line));
const requireScenario = (scenario, kind) => {
  const found = rows.find(row => row.scenario === scenario && row.kind === kind);
  assert.ok(found, `Missing evidence: ${kind} ${scenario}`);
  return found;
};
for (const scenario of ['memory-allowed', 'memory-queued-revoke', 'memory-inflight-revoke', 'memory-restart-revoke', 'cancel-running', 'approval-disconnect']) requireScenario(scenario, 'upstream-pass');
requireScenario('source-access', 'adapter-pass');
for (const scenario of ['optional-mayCapture', 'correction-leaves-old-memory', 'dream-conversation-authority', 'logs-after-forget', 'undo-after-forget', 'forget-without-profile', 'routine-once-waiting-restart', 'routine-interval-waiting-restart']) requireScenario(scenario, 'gap');
for (const type of ['once', 'interval']) {
  for (const suffix of ['wait-cancel', 'disconnect', 'late']) requireScenario(`routine-${type}-${suffix}`, 'upstream-pass');
}
requireScenario('routine-periodic-wait-superseded', 'policy-difference');
const recovery = rows.filter(row => row.kind === 'recovery');
const naive = recovery.find(row => row.scenario === 'crash-naive');
const protectedWrite = recovery.find(row => row.scenario === 'crash-protected');
assert.ok(naive && protectedWrite, 'Both fresh-process recovery receipts are required');
assert.equal(naive.detail.effects.length, 2); assert.equal(protectedWrite.detail.effects.length, 1);
assert.deepEqual(protectedWrite.detail.requests, ['query-original', 'write', 'query-original']);
const source = JSON.parse(fs.readFileSync(path.join(output, 'source-verification.json'), 'utf8'));
assert.equal(source.passed, true); assert.equal(source.commit, run.upstreamCommit);
const result = { runId: run.runId, descriptiveTests: Number(tap.match(/# tests (\d+)/)[1]), descriptiveSuitePassed: true,
  upstreamReadyForDirectAdoption: false, adapterWriteRecoveryPassed: true, endToEndProductAccepted: false,
  gateStatus: 'blocked', gaps: rows.filter(row => row.kind === 'gap').map(row => row.scenario),
  policyDifferences: ['routine-periodic-wait-superseded'],
  unverified: ['real model and Chinese memory quality', 'actual next-day service', 'timezone change across hosts', 'Android and background service', 'full upstream server/driver integration', 'permission propagation to every derived-memory read'],
  recommendation: 'Keep isolated; implement provenance and revocation across memory consumers, durable receiver receipts, and a single owner for task/wait recovery before real integration.' };
fs.writeFileSync(path.join(run.runDir, 'acceptance.json'), JSON.stringify(result, null, 2) + '\n');
fs.writeFileSync(path.join(output, 'acceptance.json'), JSON.stringify(result, null, 2) + '\n');
console.log(JSON.stringify(result, null, 2));
process.exitCode = 2;
