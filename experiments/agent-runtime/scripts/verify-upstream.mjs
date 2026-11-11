import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import ts from 'typescript';

const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.resolve(experiment, '../../output/development/agent-runtime');
const lock = JSON.parse(fs.readFileSync(path.join(experiment, 'upstream-lock.json'), 'utf8'));
const hash = (algorithm, bytes) => crypto.createHash(algorithm).update(bytes).digest('hex');
const original = path.join(experiment, '.cache/upstream');
const runnable = path.join(experiment, '.cache/runnable');
const expectedPaths = new Set(lock.files.map(entry => entry.path));
assert.equal(lock.commit, '7776162947298b73a9390fc2b75fdd24cb9087c4');
const adaptations = new Map([
  ['server/config.ts', fs.readFileSync(path.join(experiment, 'adapters/config.ts'))],
  ['package.json', Buffer.from(JSON.stringify({ type: 'module' }) + '\n')],
]);
const external = new Set();
for (const entry of lock.files) {
  assert.ok(!entry.path.startsWith('enterprise/') && !entry.path.includes('..'));
  const bytes = fs.readFileSync(path.join(original, entry.path));
  assert.equal(hash('sha256', bytes), entry.sha256, entry.path);
  assert.equal(hash('sha1', Buffer.concat([Buffer.from(`blob ${bytes.length}\0`), bytes])), entry.blobSha, entry.path);
  const running = fs.readFileSync(path.join(runnable, entry.path));
  assert.deepEqual(running, adaptations.get(entry.path) ?? bytes, `Unexpected running adaptation: ${entry.path}`);
  if (!entry.path.endsWith('.ts')) continue;
  const stripped = ts.transpileModule(running.toString('utf8'), { compilerOptions: { target: ts.ScriptTarget.ESNext, module: ts.ModuleKind.ESNext } }).outputText;
  const parsed = ts.createSourceFile(entry.path, stripped, ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
  const visit = node => {
    let specifier;
    if ((ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) && node.moduleSpecifier && ts.isStringLiteral(node.moduleSpecifier)) specifier = node.moduleSpecifier.text;
    if (ts.isCallExpression(node) && node.expression.kind === ts.SyntaxKind.ImportKeyword && node.arguments[0] && ts.isStringLiteral(node.arguments[0])) specifier = node.arguments[0].text;
    if (specifier?.startsWith('.')) assert.ok(expectedPaths.has(path.posix.normalize(path.posix.join(path.posix.dirname(entry.path), specifier))), `${entry.path} -> ${specifier}`);
    else if (specifier && !specifier.startsWith('node:')) external.add(specifier);
    ts.forEachChild(node, visit);
  };
  visit(parsed);
}
function walk(directory, prefix = '') {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const relative = path.posix.join(prefix, entry.name);
    assert.ok(!entry.isSymbolicLink(), relative);
    return entry.isDirectory() ? walk(path.join(directory, entry.name), relative) : [relative];
  });
}
assert.deepEqual(walk(runnable).sort(), [...expectedPaths].sort());
assert.deepEqual([...external].sort(), lock.externalImports);
const manifest = JSON.parse(fs.readFileSync(path.join(experiment, 'package.json'), 'utf8'));
const dependencies = JSON.parse(fs.readFileSync(path.join(experiment, 'package-lock.json'), 'utf8'));
for (const [name, version] of Object.entries({ ...manifest.dependencies, ...manifest.devDependencies })) {
  assert.match(version, /^\d+\.\d+\.\d+$/);
  assert.equal(dependencies.packages[`node_modules/${name}`].version, version);
}
for (const name of ['LICENSE', 'NOTICE', 'LICENSING.md']) assert.deepEqual(fs.readFileSync(path.join(experiment, 'licenses', `OpenMausBot-${name}`)), fs.readFileSync(path.join(original, name)));
fs.mkdirSync(path.join(experiment, 'adapters'), { recursive: true });
for (const [name, bytes] of adaptations) {
  const target = name === 'server/config.ts' ? path.join(experiment, 'adapters/config.ts') : path.join(runnable, name);
  assert.deepEqual(fs.readFileSync(target), bytes);
  const diff = spawnSync('diff', ['-U0', '-L', `upstream/${name}`, '-L', `experiment/${name}`, path.join(original, name), target], { encoding: 'utf8' });
  assert.equal(diff.status, 1, diff.stderr);
  fs.writeFileSync(path.join(experiment, 'adapters', `${path.basename(name)}.patch`), diff.stdout);
}
const result = { commit: lock.commit, verifiedFiles: lock.files.length, unchangedFiles: lock.files.length - adaptations.size,
  adaptations: [...adaptations.keys()], externalImports: [...external].sort(), dependencies: manifest.dependencies,
  enterpriseFiles: 0, originalHashChecks: 'Git blob SHA1 + SHA256', passed: true };
fs.mkdirSync(output, { recursive: true });
fs.writeFileSync(path.join(output, 'source-verification.json'), JSON.stringify(result, null, 2) + '\n');
console.log(JSON.stringify(result));
