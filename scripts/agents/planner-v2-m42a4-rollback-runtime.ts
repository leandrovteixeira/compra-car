import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { loadM44ActualSources } from './planner-v2-m42a4-actual-sources';

type Sql = (q: string) => Promise<string>;
type Docker = (args: string[], input?: string) => Promise<string>;
type Start = (name: string, authority: 'V1' | 'V2' | 'DRAINING', epoch: number) => Promise<void>;

/** Administrative CAS and actual existing Worker. Never connects to operational QA. */
export async function certifyM44Rollback(sql: Sql, docker: Docker, start: Start, commit: string) {
  const actualSources = await loadM44ActualSources(sql, 'MISSING_COMPATIBILITY');
  // The cached starting fixture contains M44 1–4. Certify rollback with the COMPLETE
  // candidate schema, not merely the early financial rehearsal schema.
  const remainingMigrations = [
    '20270101171245_qa_planner_v2_m42a4_native_handoff.sql',
    '20270101193818_qa_planner_v2_m42a4_execution_outcome_contract.sql',
    '20270101202044_qa_planner_v2_m42a4_preparation_denials.sql',
    '20270101202817_qa_planner_v2_m42a4_canonical_native_scopes.sql',
    '20270101204058_qa_planner_v2_m42a4_fipe_rpc_transaction.sql',
    '20270101205834_qa_planner_v2_m42a4_identity_card_scope.sql',
    '20270101211504_qa_planner_v2_m42a4_fipe_context_readiness.sql',
    '20270101212626_qa_planner_v2_m42a4_canonical_brand_gate.sql',
    '20270101220108_qa_planner_v2_m42a4_shared_review_projection.sql',
  ];
  for (const name of remainingMigrations)
    await sql(
      'begin;' +
        (await readFile(new URL('../../supabase/migrations/' + name, import.meta.url), 'utf8')) +
        'commit;',
    );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-legacy-price-batch.sql', import.meta.url),
      'utf8',
    ),
  );
  const financial = await sql(
    "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by id),'')) from public.agent_spend_reservations r",
  );
  // Replace only the deliberately installed V2 test spy; never drop an actual planner root.
  await sql(
    `do $spy$ begin if position('V1_PLANNER_CALLED' in pg_get_functiondef('public.claim_next_agent_job()'::regprocedure))>0 then drop function public.claim_next_agent_job();end if;end $spy$;`,
  );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-v1-runtime-originals.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-v1-completion.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(`revoke all on function public.claim_next_agent_job(),public.complete_agent_job_without_run(uuid) from public,anon,authenticated;
   grant execute on function public.claim_next_agent_job(),public.complete_agent_job_without_run(uuid),public.qa_runtime_register_worker(timestamptz,text),public.qa_m41_register_entity_worker(timestamptz,text),public.qa_s28e_recover_brand(timestamptz),public.qa_s28e_worker_policy() to service_role;
   notify pgrst,'reload schema';`);
  assert.equal(
    await sql(
      "select position('V1_PLANNER_CALLED' in pg_get_functiondef('public.claim_next_agent_job()'::regprocedure))",
    ),
    '0',
    'ROLLBACK_STILL_USES_A_PLANNER_STUB',
  );
  const drainWorker = 'bootsy-m44-drain-' + randomUUID().slice(0, 8);
  await start(drainWorker, 'DRAINING', 4);
  let drainLog = '';
  for (let n = 0; n < 30; n++) {
    drainLog = await docker(['logs', drainWorker]);
    if (drainLog.includes('PLANNER_DRAINING')) break;
    await new Promise((r) => setTimeout(r, 500));
  }
  assert.match(drainLog, /PLANNER_DRAINING/u);
  await assert.rejects(
    sql(
      `begin;set local role service_role;select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"3"}',true);select public.qa_planner_v2_claim('${new Date().toISOString()}','${commit}');rollback;`,
    ),
    /STALE|DISPATCH_FORBIDDEN/u,
  );
  await docker(['kill', drainWorker]);
  const rollback = JSON.parse(
    await sql(
      "select bootsy_authority.cas('DRAINING',4,4,'V1','isolated actual Worker rollback compatibility proof')",
    ),
  );
  assert.equal(rollback.authority, 'V1');
  assert.equal(rollback.epoch, 5);
  await assert.rejects(
    sql(
      `begin;set local role service_role;select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}',true);select * from public.claim_next_agent_job();rollback;`,
    ),
    /PLANNER_AUTHORITY_STALE/u,
  );
  // Admission requires the real compatible V1 heartbeat. A stopped V2 worker is not that proof.
  const worker = 'bootsy-m44-rollback-' + randomUUID().slice(0, 8);
  await start(worker, 'V1', 5);
  let registered = false;
  for (let n = 0; n < 60; n++) {
    registered =
      (await sql("select public.qa_runtime_worker_ready('ENTITY_SOURCE_RESEARCH_V1')")) === 't';
    if (registered) break;
    await new Promise((r) => setTimeout(r, 500));
  }
  assert.ok(registered, 'ROLLBACK_REAL_WORKER_CAPABILITY_NOT_REGISTERED');
  const job = randomUUID();
  const admission = JSON.parse(
    await sql(`with proposed as (
    select jsonb_populate_record(null::public.agent_jobs,to_jsonb(j)||jsonb_build_object('id','${job}','status','QUEUED','input',(j.input-'entityResearchReceipt')||jsonb_build_object('evidenceRevision','ISOLATED_ROLLBACK_ZERO_PROVIDER_COMPATIBILITY'))) as j
    from public.agent_jobs j where input->>'provider'='entity-source-research' and brand='BAIC' and status='COMPLETED'
      and input#>>'{entityResearch,id}' in(select id::text from public.catalog_models where model like 'M44 Runtime %') order by created_at limit 1)
    select public.qa_runtime_job_contract(p,proposed.j)||jsonb_build_object('scopeValid',bootsy_authority.entity_research_scope(proposed.j) is not null,
     'workerReady',public.qa_runtime_worker_ready('ENTITY_SOURCE_RESEARCH_V1'),'actorMatches',(proposed.j).created_by=p.actor_id,
     'revisionMatches',(proposed.j).input->>'revision'=p.version::text)
     from public.qa_execution_policy_revisions p cross join proposed order by p.version desc limit 1`),
  );
  assert.equal(admission.allowed, true, 'ROLLBACK_ADMISSION_DENIED: ' + JSON.stringify(admission));
  const admissionSql = `begin;set local statement_timeout='8s';select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"5"}',true);
  insert into public.agent_jobs(id,job_type,status,market,brand,input,created_by,created_at,updated_at)
   select '${job}',job_type,'QUEUED',market,brand,(input-'entityResearchReceipt')||jsonb_build_object('evidenceRevision','ISOLATED_ROLLBACK_ZERO_PROVIDER_COMPATIBILITY'),created_by,clock_timestamp(),clock_timestamp()
   from public.agent_jobs where input->>'provider'='entity-source-research' and brand='BAIC' and status='COMPLETED'
    and input#>>'{entityResearch,id}' in(select id::text from public.catalog_models where model like 'M44 Runtime %') order by created_at limit 1;
  commit;`;
  let admissionContentionRetries = 0;
  for (let attempt = 0; ; attempt++) {
    try {
      await sql(admissionSql);
      break;
    } catch (error) {
      // This exact NOWAIT refusal rolls back the whole transaction. Reuse the same ID;
      // never retry uncertainty, another refusal or a send/reservation error.
      if (
        attempt >= 9 ||
        !/could not obtain lock on row in relation "qa_budget_policy"/u.test(String(error))
      )
        throw error;
      admissionContentionRetries++;
      await new Promise((r) => setTimeout(r, 100 * (attempt + 1)));
    }
  }
  assert.equal(await sql(`select count(*) from public.agent_jobs where id='${job}'`), '1');
  let outcome: Record<string, unknown> = {};
  for (let n = 0; n < 90; n++) {
    outcome = JSON.parse(
      await sql(
        `select jsonb_build_object('status',status,'error',error,'receipt',input->'entityResearchReceipt') from public.agent_jobs where id='${job}'`,
      ),
    );
    if (['COMPLETED', 'FAILED'].includes(String(outcome.status))) break;
    await new Promise((r) => setTimeout(r, 1000));
  }
  const log = await docker(['logs', worker]);
  await docker(['kill', worker]);
  assert.equal(outcome.status, 'COMPLETED', JSON.stringify({ outcome, log: log.slice(-3000) }));
  assert.equal((outcome.receipt as Record<string, unknown>).outcome, 'SOURCE_UNAVAILABLE');
  assert.equal(
    await sql(
      "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by id),'')) from public.agent_spend_reservations r",
    ),
    financial,
  );
  return {
    version: 'M44_WORKER_ROLLBACK_V1',
    candidateMigrationsInstalled: 13,
    admissionContentionRetries,
    isolated: true,
    draining: { authority: 'DRAINING', epoch: 4, processReceipt: true },
    rollback,
    staleV2Rejected: true,
    staleV1Rejected: true,
    legacyPlanner: 'REAL_CAPTURED_QA_ROOTS_NO_STUB',
    actualSources,
    jobId: job,
    admission,
    outcome,
    financialHistoryUnchanged: true,
    qaConnections: 0,
    externalProviderCalls: 0,
    limitation:
      'One queued zero-provider compatibility job. Other service rollback entrypoints are certified separately.',
  };
}
