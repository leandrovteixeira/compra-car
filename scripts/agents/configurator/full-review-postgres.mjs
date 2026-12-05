import { spawn } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { buildQaSchema, compareQaSchema } from './qa-schema-clone.mjs';
const root = new URL('../../../', import.meta.url);
const name = 'bootsy-s27-full-' + randomUUID().slice(0, 8);
const network = name + '-net';
let endpoint;
export function docker(args, input = '') {
  return new Promise((resolve, reject) => {
    const env = { ...process.env };
    delete env.DOCKER_HOST;
    delete env.DOCKER_CONTEXT;
    const p = spawn('docker', endpoint ? ['--host', endpoint, ...args] : args, {
      cwd: root,
      env,
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    let out = '',
      err = '';
    p.stdout.on('data', (b) => (out += b));
    p.stderr.on('data', (b) => (err += b));
    p.on('error', reject);
    p.on('close', (c) =>
      c === 0 ? resolve((args[0] === 'logs' ? out + err : out).trim()) : reject(new Error(err)),
    );
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
}
let dbAdmin = 'supabase_admin';
const sql = (input) =>
  docker(
    [
      'exec',
      '-i',
      name,
      'psql',
      '-h',
      '127.0.0.1',
      '-U',
      dbAdmin,
      '-d',
      'postgres',
      '-X',
      '-q',
      '-A',
      '-t',
      '-v',
      'ON_ERROR_STOP=1',
    ],
    input,
  );
const path = process.argv[2];
if (!path) throw new Error('Read-only full QA catalog snapshot path required');
const snapshot = JSON.parse(await readFile(path, 'utf8'));
const plan = buildQaSchema(snapshot);
let started = false;
let networkMade = false;
try {
  endpoint = (
    await docker(['context', 'inspect', '--format', '{{.Endpoints.docker.Host}}'])
  ).trim();
  if (!endpoint.startsWith('npipe:////./pipe/') && endpoint !== 'unix:///var/run/docker.sock')
    throw new Error('LOCAL_DOCKER_REQUIRED');
  await docker(['network', 'create', '--internal', network]);
  networkMade = true;
  await docker([
    'run',
    '-d',
    '--name',
    name,
    '--network',
    network,
    '-e',
    'POSTGRES_HOST_AUTH_METHOD=trust',
    '-e',
    'POSTGRES_USER=supabase_admin',
    '-e',
    'POSTGRES_DB=postgres',
    '-e',
    'PGDATA=/var/lib/postgresql/data',
    '--tmpfs',
    '/docker-entrypoint-initdb.d',
    'public.ecr.aws/supabase/postgres:17.6.1.147',
    'postgres',
    '-D',
    '/var/lib/postgresql/data',
    '-c',
    'unix_socket_directories=/var/run/postgresql',
    '-c',
    'listen_addresses=*',
    '-c',
    'shared_preload_libraries=pg_cron,pg_net,pg_stat_statements',
    '-c',
    'cron.database_name=postgres',
  ]);
  started = true;
  for (let i = 0; i < 80; i++) {
    try {
      await sql('select 1');
      break;
    } catch (error) {
      if (i === 79) throw error;
      await new Promise((r) => setTimeout(r, 500));
    }
  }
  await sql(plan.pre);
  let pending = [...plan.views];
  while (pending.length) {
    const remaining = [];
    for (const v of pending) {
      try {
        await sql(v.sql);
      } catch {
        remaining.push(v);
      }
    }
    if (remaining.length === pending.length)
      throw new Error('Unresolved view dependencies: ' + remaining.map((v) => v.name).join(','));
    pending = remaining;
  }
  await sql(plan.post);
  dbAdmin = 'supabase_admin';
  const exportQuery = await readFile(
    new URL('docs/agents/S27_QA_SCHEMA_EXPORT_READONLY.sql', root),
    'utf8',
  );
  const restored = JSON.parse(await sql('set search_path=public,extensions;\n' + exportQuery));
  const differences = compareQaSchema(snapshot, restored);
  await writeFile(
    new URL('.local-reports/s27/full-schema-parity.json', root),
    JSON.stringify(differences, null, 2),
  );
  if (Object.keys(differences).length)
    throw new Error('Schema parity differences: ' + JSON.stringify(differences).slice(0, 1800));
  console.log('PASS full catalog restore ' + JSON.stringify(plan.manifest));
  await writeFile(
    new URL('.local-reports/s27/full-schema-manifest.json', root),
    JSON.stringify(plan.manifest, null, 2),
  );
  // Drafts and transactional integration tests are applied only to this disposable database.
  for (const file of [
    'S27_SHARED_SPEC_REVIEW_GUARD_DRAFT.sql',
    'S27_CANONICAL_SPEC_REVIEW_DRAFT.sql',
    'S27_OPERATOR_BIND_REVIEW_DRAFT.sql',
    'S27_OPERATOR_SPEC_REVIEW_DRAFT.sql',
    'S27_SPEC_CASE_MATERIALIZATION_DRAFT.sql',
    'S27_PERSISTENT_REVIEW_DRAFT.sql',
  ]) {
    const body = await readFile(new URL('docs/agents/' + file, root), 'utf8');
    await sql('set role postgres;\n' + body + '\nreset role;');
  }
  console.log('PASS review drafts installed against full QA schema');
  const { fullReviewScenarios } = await import('./full-review-scenarios.ts');
  await fullReviewScenarios({
    sql,
    docker,
    name,
    authMigrationVersions: snapshot.authMigrationVersions,
  });
} catch (error) {
  console.error(String(error).slice(0, 6000));
  throw new Error('FULL_SCHEMA_VALIDATION_FAILED');
} finally {
  if (started) await docker(['rm', '-f', name]);
  if (networkMade) await docker(['network', 'rm', network]);
}
