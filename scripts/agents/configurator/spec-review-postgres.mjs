// Disposable, network-isolated compatibility fixture. NOT a full QA schema clone.
import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
const root = new URL('../../../', import.meta.url);
const name = 'bootsy-s27-review-' + randomUUID().slice(0, 8);
let endpoint = null;
function docker(args, input = '') {
  return new Promise((resolve, reject) => {
    const env = { ...process.env };
    delete env.DOCKER_HOST;
    delete env.DOCKER_CONTEXT;
    const child = spawn('docker', endpoint ? ['--host', endpoint, ...args] : args, {
      cwd: root,
      env,
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    let out = '',
      err = '';
    child.stdout.on('data', (b) => {
      out += b;
    });
    child.stderr.on('data', (b) => {
      err += b;
    });
    child.on('error', reject);
    child.on('close', (code) => (code === 0 ? resolve(out) : reject(new Error(err))));
    child.stdin.on('error', () => {});
    child.stdin.end(input);
  });
}
const sql = (input) =>
  docker(
    // initdb's temporary server accepts only Unix sockets. TCP proves final-server readiness.
    [
      'exec',
      '-i',
      name,
      'psql',
      '-h',
      '127.0.0.1',
      '-U',
      'postgres',
      '-X',
      '-q',
      '-t',
      '-A',
      '-v',
      'ON_ERROR_STOP=1',
    ],
    input,
  );
const file = (path) => readFile(new URL('docs/agents/' + path, root), 'utf8');
function assert(value, message) {
  if (!value) throw new Error(message);
}
async function rejected(input, code) {
  try {
    await sql(input);
  } catch (error) {
    assert(String(error).includes(code), 'Unexpected SQL failure: ' + error);
    return;
  }
  throw new Error('Expected ' + code);
}
let created = false;
try {
  endpoint = (
    await docker(['context', 'inspect', '--format', '{{.Endpoints.docker.Host}}'])
  ).trim();
  if (
    !endpoint.startsWith('npipe:////./pipe/') &&
    endpoint !== 'unix:///var/run/docker.sock' &&
    endpoint !== 'unix:///run/user/1000/docker.sock'
  )
    throw new Error('Only a local Docker endpoint is allowed');
  await docker([
    'run',
    '-d',
    '--name',
    name,
    '--network',
    'none',
    '-e',
    'POSTGRES_HOST_AUTH_METHOD=trust',
    'postgres:17',
  ]);
  created = true;
  for (let i = 0; i < 60; i++) {
    try {
      await sql('select 1');
      break;
    } catch (error) {
      if (i === 59) throw error;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
  }
  let smoke = await file('S27_CANONICAL_SPEC_REVIEW_SMOKE.sql');
  for (const path of [
    'S27_SHARED_SPEC_REVIEW_GUARD_DRAFT.sql',
    'S27_CANONICAL_SPEC_REVIEW_DRAFT.sql',
  ]) {
    const contents = await file(path);
    smoke = smoke.replace('\\ir ' + path, () => contents);
  }
  await sql(smoke);
  console.log('PASS canonical LINK/LEARN/BOTH/REJECT, replay, conflicts and rollback');
  const setup = smoke.slice(smoke.indexOf('begin;') + 6, smoke.indexOf('DO $test$'));
  await sql(
    setup +
      `
    alter table agent_runs add column run_mode text, add column brand text;
    alter table spec_field_aliases alter column id set default gen_random_uuid();
    alter table agent_findings add column payload jsonb, add column subject jsonb;
    alter table specs add column code text;
    alter table products add column version text;
    alter table agent_review_cases alter column id set default gen_random_uuid();
    alter table agent_review_cases alter column revision set default 1;
    alter table agent_review_cases add column scope_key text unique, add column source_observed_at timestamptz;
    alter table agent_decision_events add column canonical_kind text, add column canonical_target_ref text;
    create table agent_reviews(finding_id uuid,decision text,note text,reviewed_by uuid);
    create table agent_evidence(finding_id uuid,metadata jsonb,excerpt text);
    create table agent_operator_spec_value_bindings(finding_id uuid primary key,product_id bigint,
      model_year int,spec_id bigint,numeric_value numeric,is_present boolean,input_unit text,
      measurement_method text,source_sha256 text,source_url text,source_page int,
      operator_confirmed_applicability boolean,actor_id uuid);
  ` +
      (await file('S27_OPERATOR_BIND_REVIEW_DRAFT.sql')) +
      (await file('S27_OPERATOR_SPEC_REVIEW_DRAFT.sql')),
  );
  const actor = '11111111-1111-4111-8111-111111111111';
  const finding = '22222222-2222-4222-8222-222222222222';
  const run = '33333333-3333-4333-8333-333333333333';
  const c = '44444444-4444-4444-8444-444444444444';
  const f2 = '55555555-5555-4555-8555-555555555555';
  const source =
    'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/import-engine-documents/agent-spec-inbox/test.pdf';
  const claims = `select set_config('request.jwt.claim.sub','${actor}',false);`;
  const operator = (target = 11, action = 'LEARN') =>
    `select s27_operator_spec_decision('${finding}','operator-fingerprint',${target},'${action}',null,true,'OEM_CATALOG','${actor}');`;
  const canonical = `select s27_commit_spec_review('${c}',1,'canonical-fingerprint','${actor}','canonical-key','LEARN',null,'alias');`;
  await sql(`
    insert into profiles values('${actor}','master','active');
    insert into specs(id,type,spec_set,is_active,code) values(11,'binary','A',true,'A'),(12,'binary','B',true,'B');
    insert into agent_runs(id,agent_type,status,market,run_mode,brand)
      values('${run}','SPEC_INTELLIGENCE','COMPLETED','BR','OPERATOR_DOCUMENT_INBOX_REVIEW','Jeep');
    insert into agent_findings(id,run_id,finding_type,fingerprint,requires_review,proposal,payload,subject)
      values('${finding}','${run}','UNMATCHED_SPEC','operator-fingerprint',true,
        '{"reviewOnly":true,"kind":"binary","sourceLabel":"Câmera 360°","rawValue":"Sim"}',
        jsonb_build_object('sourceAuthority','OPERATOR_UPLOADED_UNVERIFIED','sourceDocumentSha256',repeat('a',64),
          'sourceUrl','${source}','sourcePage',1),
        '{"productId":1,"modelYear":2027,"model":"Compass","officialVersionLabel":"Sport"}');
    insert into agent_evidence values('${finding}',jsonb_build_object('sourceSha256',repeat('a',64)),'Câmera 360°');
    insert into products(id,mmv_id,brand,model,version,model_year,is_active)
      values(1,gen_random_uuid(),'Jeep','Compass','Sport',2027,true);
    insert into agent_findings(id,run_id,finding_type,fingerprint,requires_review,proposal,subject_key)
      values('${f2}','${run}','SEMANTIC_SPEC_REVIEW','canonical-fingerprint',true,
        jsonb_build_object('schemaVersion','canonical-spec-review-v1','links','[]'::jsonb,'aliases',
          jsonb_build_array(jsonb_build_object('selectionId','alias','specId',12,'kind','binary',
          'categoryKey','B','locale','pt-BR','sourceContextKey','GLOBAL','label','CAMERA  360!',
          'verified',true,'conflict',false,'evidence',jsonb_build_object('sourceUrl','https://www.jeep.com.br/compass/monte.html','text','Camera'),
          'evidenceHash',encode(sha256(convert_to(jsonb_build_object('sourceUrl','https://www.jeep.com.br/compass/monte.html','text','Camera')::text,'UTF8')),'hex')))), 'camera');
    insert into agent_review_cases(id,source_kind,case_kind,status,revision,source_ref,source_snapshot_fingerprint)
      values('${c}','AGENT_PLATFORM','SPEC_AMBIGUOUS','WAITING',1,'${f2}','canonical-fingerprint');
  `);
  await rejected(operator(), 'S27_ACTOR_IDENTITY_MISMATCH');
  await rejected(
    "select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false);" +
      operator(),
    'S27_ACTOR_IDENTITY_MISMATCH',
  );
  await sql(claims + operator());
  await sql(claims + operator());
  await rejected(claims + operator(12), 'S27_IDEMPOTENCY_CONFLICT');
  await rejected(claims + canonical, 'S27_ALIAS_CONFLICT');
  assert(
    (await sql('select count(*) from product_specs')).trim() === '0',
    'LEARN linked a vehicle',
  );
  await sql(
    'delete from spec_field_aliases; delete from agent_decision_events; delete from agent_reviews; delete from agent_review_cases where scope_key is not null;',
  );
  // Race the real two RPCs. Exactly one conceptual target must win.
  const race = await Promise.allSettled([sql(claims + operator()), sql(claims + canonical)]);
  assert(
    race.filter((r) => r.status === 'fulfilled').length === 1,
    'Cross-RPC conflict did not reject one writer',
  );
  assert(
    race
      .filter((r) => r.status === 'rejected')
      .every((r) => String(r.reason).includes('S27_ALIAS_CONFLICT')),
    'Unexpected race failure',
  );
  assert(
    (await sql('select count(distinct target_spec_id) from spec_field_aliases')).trim() === '1',
    'Conflicting global targets',
  );
  console.log(
    'PASS cross-RPC concurrent divergent target, actor binding, master authorization, replay and LEARN isolation',
  );
  await sql(
    'delete from spec_field_aliases; delete from agent_decision_events; delete from agent_reviews; delete from agent_review_cases where scope_key is not null;',
  );
  await sql(`update agent_review_cases set status='WAITING',revision=1 where id='${c}';
    update agent_findings set proposal=jsonb_set(jsonb_set(proposal,'{aliases,0,specId}','11'),'{aliases,0,categoryKey}','"A"')
    where id='${f2}';`);
  await Promise.all([sql(claims + operator()), sql(claims + canonical)]);
  assert(
    (await sql('select count(*) from spec_field_aliases')).trim() === '1',
    'Same target produced duplicate aliases',
  );
  console.log('PASS cross-RPC concurrent same target reuses one alias across categories');
  await sql(
    'delete from spec_field_aliases; delete from agent_decision_events; delete from agent_reviews; delete from agent_review_cases where scope_key is not null;',
  );
  // Prove the nested LINK rolls back if a later alias journal write fails.
  await sql(
    "create function fail_alias_insert() returns trigger language plpgsql as $$begin raise exception 'INJECTED_ALIAS_FAILURE';end;$$; create trigger fail_alias after insert on spec_field_aliases for each row execute function fail_alias_insert();",
  );
  await rejected(claims + operator(11, 'BOTH'), 'INJECTED_ALIAS_FAILURE');
  assert(
    (await sql('select count(*) from product_specs')).trim() === '0',
    'BOTH left partial value',
  );
  assert(
    (await sql('select count(*) from agent_operator_spec_value_bindings')).trim() === '0',
    'BOTH left partial binding',
  );
  await sql('drop trigger fail_alias on spec_field_aliases;');
  await sql(
    "update agent_findings set proposal=proposal-'reviewOnly' where finding_type='UNMATCHED_SPEC';",
  );
  await rejected(claims + operator(), 'OPERATOR_SPEC_FINDING_INELIGIBLE');
  assert(
    (
      await sql(
        "select has_function_privilege('authenticated','s27_operator_spec_decision(uuid,text,bigint,text,numeric,boolean,text,uuid)','EXECUTE')",
      )
    ).trim() === 'f',
    'Public RPC execute leaked',
  );
  console.log(
    'PASS operator BOTH rollback, missing JSON fail-closed and authenticated EXECUTE denied',
  );
  // Trigger protects writers that never call either RPC; same target concurrent replay is safe.
  await sql('delete from spec_field_aliases;');
  const insert = (category, target) =>
    `insert into spec_field_aliases(id,locale,category_key,source_context_key,value_type,alias,alias_key,target_spec_id) values(gen_random_uuid(),'pt-BR','${category}','GLOBAL','binary','Faróis LED','old-key',${target});`;
  await Promise.all([sql(insert('A', 11)), sql(insert('B', 11))]);
  await rejected(insert('C', 12), 'S27_ALIAS_CONFLICT');
  console.log(
    'PASS legacy direct writers, accents/punctuation normalization and concurrent same target',
  );
  console.log(
    'LIMIT: compatibility fixture only; use full-review-postgres for schema/Auth validation. Remote writes=0.',
  );
} finally {
  if (created) await docker(['rm', '-f', name]);
}
