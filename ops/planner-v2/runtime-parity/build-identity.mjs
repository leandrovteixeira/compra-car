import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
process.chdir('/app');
const service = process.argv[2],
  sha = process.env.SOURCE_SHA;
const source = JSON.parse(readFileSync('ops/planner-v2/railway-certification/services.json'))[
  service
];
if (!source || !/^[a-f0-9]{40}$/u.test(sha ?? '')) throw Error('PARITY_SOURCE_REQUIRED');
for (const path of ['Legacy', '.git', '.env', '.local-reports'])
  if (existsSync(path)) throw Error('PARITY_EXCLUDED_PATH_PRESENT');
const files = [
  'pnpm-lock.yaml',
  ...source.files,
  'ops/planner-v2/runtime-parity/install-worker-runtime.sh',
  'ops/planner-v2/runtime-parity/Dockerfile.' + service,
];
const identity = {
  version: 'M42B2_RUNTIME_PARITY_V1',
  service,
  sha,
  cmd: source.cmd,
  wrappers: source.wrappers,
  node: process.version,
  pnpm: execFileSync('pnpm', ['--version'], { encoding: 'utf8' }).trim(),
  packageInventory: execFileSync('dpkg-query', ['-W', '-f=${Package}\t${Version}\n'], {
    encoding: 'utf8',
  })
    .trim()
    .split('\n')
    .sort(),
  hashes: Object.fromEntries(
    files.map((p) => [p, createHash('sha256').update(readFileSync(p)).digest('hex')]),
  ),
};
writeFileSync('ops/planner-v2/runtime-parity/identity.json', JSON.stringify(identity));
