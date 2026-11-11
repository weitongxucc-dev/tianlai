import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import ts from 'typescript';

const experiment = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const project = path.resolve(experiment, '../..');
const evidence = path.join(project, 'output/research-agent-deep/2026-11-11/openmosebot');
const cache = path.join(experiment, '.cache/upstream');
const runnable = path.join(experiment, '.cache/runnable');
const commit = '7776162947298b73a9390fc2b75fdd24cb9087c4';
const lockPath = path.join(experiment, 'upstream-lock.json');
const seeds = [
  'server/runtime/runtime.ts', 'server/runtime/store.ts', 'server/memory-upkeep.ts',
  'server/memory-forget.ts', 'server/memory-journal.ts', 'server/routine-schedules.ts',
  'server/routine-due.ts', 'server/routine-event-receipts.ts', 'server/send-idempotency.ts',
  'server/drivers/chat-tool-approval.ts', 'server/routines.ts', 'LICENSE', 'NOTICE', 'LICENSING.md', 'package.json',
];
const digest = (algorithm, content) => crypto.createHash(algorithm).update(content).digest('hex');
const blobHash = content => digest('sha1', Buffer.concat([Buffer.from(`blob ${content.length}\0`), content]));
const readIfPresent = async file => {
  try { return await fs.readFile(file); }
  catch (error) { if (error.code !== 'ENOENT') throw error; return undefined; }
};
const savedLock = await readIfPresent(lockPath);
const lock = savedLock ? JSON.parse(savedLock) : null;
const extend = process.argv.includes('--extend');
if (lock && lock.commit !== commit) throw new Error('Unexpected upstream commit');
const capturedTree = lock && !extend ? null : JSON.parse(await fs.readFile(path.join(evidence, 'milind-soni-OpenMausBot-tree.json'), 'utf8'));
const known = new Map((capturedTree?.tree ?? []).map(entry => [entry.path, entry]));
for (const entry of lock?.files ?? []) known.set(entry.path, entry);
const files = new Map();
const externalImports = new Set();
const queue = lock && !extend ? lock.files.map(entry => entry.path) : [...seeds, ...(lock?.files.map(entry => entry.path) ?? [])];
for (let cursor = 0; cursor < queue.length; cursor += 1) {
  const sourcePath = queue[cursor];
  if (files.has(sourcePath)) continue;
  if (sourcePath.startsWith('enterprise/') || sourcePath.includes('..')) throw new Error(`Forbidden source path ${sourcePath}`);
  const entry = known.get(sourcePath);
  if (!entry || (entry.type && entry.type !== 'blob')) throw new Error(`Missing pinned blob ${sourcePath}`);
  const expectedBlob = entry.blobSha ?? entry.sha;
  let bytes = await readIfPresent(path.join(cache, sourcePath));
  bytes ??= await readIfPresent(path.join(evidence, 'source', sourcePath));
  if (!bytes) {
    const response = JSON.parse(execFileSync('gh', ['api', `repos/milind-soni/OpenMausBot/git/blobs/${expectedBlob}`], {
      encoding: 'utf8', maxBuffer: 4 * 1024 * 1024, timeout: 30_000,
    }));
    if (response.encoding !== 'base64') throw new Error(`Unsupported encoding for ${sourcePath}`);
    bytes = Buffer.from(response.content, 'base64');
  }
  const sha256 = digest('sha256', bytes);
  if (blobHash(bytes) !== expectedBlob || (entry.sha256 && sha256 !== entry.sha256)) throw new Error(`Integrity mismatch ${sourcePath}`);
  await fs.mkdir(path.dirname(path.join(cache, sourcePath)), { recursive: true });
  await fs.writeFile(path.join(cache, sourcePath), bytes);
  files.set(sourcePath, { path: sourcePath, blobSha: expectedBlob, sha256, bytes: bytes.length });
  console.log(`verified ${sourcePath}`);
  if ((lock && !extend) || !sourcePath.endsWith('.ts')) continue;
  if (sourcePath === 'server/config.ts') continue;
  const stripped = ts.transpileModule(bytes.toString('utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ESNext, module: ts.ModuleKind.ESNext },
  }).outputText;
  const parsed = ts.createSourceFile(sourcePath, stripped, ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
  const imports = [];
  const visit = node => {
    if ((ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) && node.moduleSpecifier && ts.isStringLiteral(node.moduleSpecifier)) imports.push(node.moduleSpecifier.text);
    if (ts.isCallExpression(node) && node.expression.kind === ts.SyntaxKind.ImportKeyword && node.arguments[0] && ts.isStringLiteral(node.arguments[0])) imports.push(node.arguments[0].text);
    ts.forEachChild(node, visit);
  };
  visit(parsed);
  for (const specifier of imports) {
    if (specifier.startsWith('node:')) continue;
    if (!specifier.startsWith('.')) { externalImports.add(specifier); continue; }
    const dependency = path.posix.normalize(path.posix.join(path.posix.dirname(sourcePath), specifier));
    queue.push(dependency);
  }
  if (files.size > 100) throw new Error('Dependency graph exceeds experiment scope');
}
for (const sourcePath of files.keys()) {
  await fs.mkdir(path.dirname(path.join(runnable, sourcePath)), { recursive: true });
  await fs.copyFile(path.join(cache, sourcePath), path.join(runnable, sourcePath));
}
await fs.copyFile(path.join(experiment, 'adapters/config.ts'), path.join(runnable, 'server/config.ts'));
await fs.writeFile(path.join(runnable, 'package.json'), JSON.stringify({ type: 'module' }) + '\n');
await fs.mkdir(path.join(experiment, 'licenses'), { recursive: true });
for (const name of ['LICENSE', 'NOTICE', 'LICENSING.md']) {
  await fs.copyFile(path.join(cache, name), path.join(experiment, 'licenses', `OpenMausBot-${name}`));
}
const manifest = lock && !extend ? lock : {
  repository: 'https://github.com/milind-soni/OpenMausBot', commit,
  rootTree: '8bc624f505da9333bb18609bd9a4538ee8764a4e',
  files: [...files.values()].sort((left, right) => left.path.localeCompare(right.path)),
  externalImports: [...externalImports].sort(), seeds,
};
if (!lock || extend) await fs.writeFile(lockPath, JSON.stringify(manifest, null, 2) + '\n');
console.log(JSON.stringify({ commit, verifiedFiles: files.size, externalImports: manifest.externalImports }));
