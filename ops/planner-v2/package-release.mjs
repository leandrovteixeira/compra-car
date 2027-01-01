import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { mkdir, stat, writeFile } from 'node:fs/promises';
import path from 'node:path';

// Local review package only. No deployment, database connection, deletion or history rewrite.
const root = process.cwd(),
  out = path.resolve(root, '.local-reports/m42a4/release');
if (path.relative(root, out).startsWith('..')) throw Error('PACKAGE_OUTSIDE_WORKSPACE');
await mkdir(out, { recursive: true });
const git = (args) =>
  execFileSync('git', args, { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 }).trim();
const sha = git(['rev-parse', 'HEAD']);
const reviewBase = git(['rev-parse', '1ec7268c']);
const integrationBase = git(['rev-parse', 'bf2d805e']);
if (git(['diff', '--name-only', reviewBase, 'HEAD', '--', 'Legacy']))
  throw Error('PROTECTED_LEGACY_DIFF');
const reviewDiff = path.join(out, 'source.patch');
await writeFile(
  reviewDiff,
  execFileSync(
    'git',
    [
      'diff',
      '--binary',
      reviewBase,
      'HEAD',
      '--',
      '.',
      ':(exclude)docs/agents/receipts',
      ':(exclude,glob)scripts/agents/test/fixtures/*.json',
      ':(exclude)Legacy',
    ],
    { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 },
  ),
);
const integrationDiff = path.join(out, 'integration.patch');
await writeFile(
  integrationDiff,
  execFileSync(
    'git',
    [
      'diff',
      '--binary',
      integrationBase,
      'HEAD',
      '--',
      '.',
      ':(exclude)docs/agents/receipts',
      ':(exclude,glob)scripts/agents/test/fixtures/*.json',
      ':(exclude)Legacy',
    ],
    { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 },
  ),
);
const paths = git(['ls-files', '-z']).split('\0').filter(Boolean);
const evidence = paths.filter((p) => p.startsWith('docs/agents/receipts/'));
const fixtures = paths.filter((p) => /^scripts\/agents\/test\/fixtures\/[^/]+\.json$/u.test(p));
const source = paths.filter(
  (p) => !evidence.includes(p) && !fixtures.includes(p) && !/^Legacy(?:\/|$)/iu.test(p),
);
const digest = async (p) => {
  const h = createHash('sha256');
  for await (const b of createReadStream(p)) h.update(b);
  return h.digest('hex');
};
const manifest = [];
for (const p of [...source, ...fixtures, ...evidence]) {
  if (
    path.isAbsolute(p) ||
    p.split('/').includes('..') ||
    (/(^|\/)\.env(?:\.|$)/u.test(p) && !p.endsWith('.example'))
  )
    throw Error('PACKAGE_PATH_REJECTED');
  manifest.push({
    path: p,
    bytes: (await stat(p)).size,
    sha256: await digest(p),
    package: evidence.includes(p) ? 'evidence' : fixtures.includes(p) ? 'fixtures' : 'source',
  });
}
for (const [name, files] of [
  ['source', source],
  ['fixtures', fixtures],
  ['evidence', evidence],
]) {
  const list = path.join(out, name + '.files');
  await writeFile(list, files.join('\n') + '\n');
  execFileSync('tar', ['-czf', path.join(out, name + '.tgz'), '-T', list], { stdio: 'inherit' });
}
await writeFile(
  path.join(out, 'manifest.json'),
  JSON.stringify(
    {
      version: 'M44_REVIEW_PACKAGE_V1',
      sourceSha: sha,
      sourceDirty: git(['status', '--porcelain']).length > 0,
      legacyIncluded: false,
      reviewDiff: { baseSha: reviewBase, path: 'source.patch', sha256: await digest(reviewDiff) },
      integrationDiff: {
        baseSha: integrationBase,
        path: 'integration.patch',
        sha256: await digest(integrationDiff),
      },
      files: manifest,
      archives: await Promise.all(
        ['source', 'fixtures', 'evidence'].map(async (name) => ({
          name: name + '.tgz',
          sha256: await digest(path.join(out, name + '.tgz')),
        })),
      ),
    },
    null,
    2,
  ) + '\n',
);
console.log(
  JSON.stringify({
    sourceSha: sha,
    sourceFiles: source.length,
    fixtureFiles: fixtures.length,
    evidenceFiles: evidence.length,
    manifestSha256: await digest(path.join(out, 'manifest.json')),
  }),
);
