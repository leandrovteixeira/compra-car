import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, existsSync } from 'node:fs';

const service = process.argv[2];
const manifest = JSON.parse(
  readFileSync('ops/planner-v2/railway-certification/services.json', 'utf8'),
)[service];
const sha = process.env.RAILWAY_GIT_COMMIT_SHA;
if (!manifest || !/^[a-f0-9]{40}$/u.test(sha ?? ''))
  throw Error('ARTIFACT_BUILD_IDENTITY_REQUIRED');
for (const path of ['Legacy', '.git', '.env', '.local-reports'])
  if (existsSync(path)) throw Error('ARTIFACT_EXCLUDED_PATH_PRESENT');
const files = [
  'pnpm-lock.yaml',
  'ops/planner-v2/railway-certification/diagnostic.mjs',
  `ops/planner-v2/railway-certification/Dockerfile.${service}`,
  ...manifest.files,
];
const identity = {
  version: 'M42B1_INERT_ARTIFACT_V1',
  service,
  sha,
  cmd: manifest.cmd,
  operationalWrappersNotExecuted: manifest.wrappers,
  hashes: Object.fromEntries(
    files.map((path) => [path, createHash('sha256').update(readFileSync(path)).digest('hex')]),
  ),
};
writeFileSync('ops/planner-v2/railway-certification/identity.json', JSON.stringify(identity));
