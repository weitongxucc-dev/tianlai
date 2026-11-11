import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const project = path.resolve(experiment, '../..');
const output = path.join(project, 'output/development/agent-runtime/revocation');
const originalLock = JSON.parse(fs.readFileSync(path.join(experiment, 'upstream-lock.json'), 'utf8'));
const extraLock = JSON.parse(fs.readFileSync(path.join(experiment, 'revocation-upstream-lock.json'), 'utf8'));
const verifyOnly = process.argv.includes('--verify');
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const patch = path.join(experiment, 'adapters/revocation/source-authority.patch');
const guarded = path.join(experiment, '.cache/guarded');
assert.equal(extraLock.commit, originalLock.commit);
assert.equal(extraLock.repository, 'milind-soni/OpenMausBot');
execFileSync(process.execPath, ['scripts/verify-upstream.mjs'], { cwd: experiment, stdio: 'pipe' });
const originals = new Map(originalLock.files.map(entry => [entry.path, entry]));
for (const entry of extraLock.files) {
  assert.ok(!originals.has(entry.path));
  assert.ok(entry.path === 'server/about-me.ts');
  const target = path.join(experiment, '.cache/additional-upstream', entry.path);
  if (!fs.existsSync(target)) {
    assert.ok(!verifyOnly, `Missing extra source: run prepare:revocation first`);
    const response = JSON.parse(execFileSync('gh', ['api', `repos/${extraLock.repository}/git/blobs/${entry.blobSha}`], { encoding: 'utf8', timeout: 30_000 }));
    assert.equal(response.encoding, 'base64');
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, Buffer.from(response.content, 'base64'));
  }
  const bytes = fs.readFileSync(target);
  assert.equal(bytes.length, entry.bytes);
  assert.equal(hash(bytes), entry.sha256);
  assert.equal(crypto.createHash('sha1').update(Buffer.concat([Buffer.from(`blob ${bytes.length}\0`), bytes])).digest('hex'), entry.blobSha);
  originals.set(entry.path, entry);
}
function walk(directory, prefix = '') {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const relative = path.posix.join(prefix, entry.name);
    assert.ok(!entry.isSymbolicLink(), relative);
    return entry.isDirectory() ? walk(path.join(directory, entry.name), relative) : [relative];
  });
}
const staging = fs.mkdtempSync(path.join(experiment, '.cache/revocation-verify-'));
try {
  fs.cpSync(path.join(experiment, '.cache/runnable'), staging, { recursive: true });
  for (const entry of extraLock.files) fs.copyFileSync(path.join(experiment, '.cache/additional-upstream', entry.path), path.join(staging, entry.path));
  execFileSync('git', ['apply', '--unidiff-zero', `--directory=${path.relative(project, staging)}`, patch], { cwd: project, stdio: 'pipe' });
  if (!verifyOnly) {
    assert.ok(!fs.existsSync(guarded) || !fs.lstatSync(guarded).isSymbolicLink());
    fs.rmSync(guarded, { recursive: true, force: true });
    fs.cpSync(staging, guarded, { recursive: true });
  }
  assert.deepEqual(walk(guarded).sort(), [...originals.keys()].sort());
  const files = [...originals.values()].map(entry => {
    const bytes = fs.readFileSync(path.join(guarded, entry.path));
    assert.deepEqual(bytes, fs.readFileSync(path.join(staging, entry.path)), `Unlisted adaptation: ${entry.path}`);
    return { path: entry.path, originalSha256: entry.sha256, guardedSha256: hash(bytes), changed: hash(bytes) !== entry.sha256 };
  });
  const result = { passed: true, commit: extraLock.commit, originalFiles: files.length,
    originalHashChecks: 'Git blob SHA1 + SHA256', enterpriseFiles: 0, additionalDependencies: [],
    adaptedFiles: files.filter(file => file.changed).map(file => file.path), patchSha256: hash(fs.readFileSync(patch)), files };
  fs.mkdirSync(output, { recursive: true });
  fs.writeFileSync(path.join(output, 'source-verification.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(JSON.stringify({ ...result, files: undefined }));
} finally {
  fs.rmSync(staging, { recursive: true, force: true });
}
