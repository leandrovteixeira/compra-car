import { createHash, randomUUID } from 'node:crypto';
type Sql = (query: string) => Promise<string>;
type Row = Record<string, unknown>;
const lit = (s: string) => "'" + s.replace(/'/gu, "''") + "'";
const json = (v: unknown) => lit(JSON.stringify(v)) + '::jsonb';

/** Network-none PG harness only. Each case rolls back in one psql session. */
export async function certifyExecutionContracts(sql: Sql, boot: string, commit: string) {
  const headers = {
    'x-bootsy-protocol': 'PLANNER_AUTHORITY_V1',
    'x-bootsy-authority': 'V2',
    'x-bootsy-epoch': '2',
  };
  const sync = `insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id)
    select o.event_id,o.entity_key,o.entity_revision,f.id from bootsy_planner_v2.outbox o cross join lateral
    (select id from bootsy_planner_v2.ledger_frames order by created_at desc limit 1) f on conflict do nothing;`;
  const agents = [
    'BRAND_CONNECTOR',
    'MMV_DISCOVERY',
    'PRODUCT_YEAR',
    'FIPE_DISCOVERY',
    'PRICE_INTELLIGENCE',
    'SPEC_INTELLIGENCE',
  ];
  const schedules = Object.fromEntries(agents.map((a) => [a, { autoRun: true }]));
  const limits = Object.fromEntries(
    agents.map((a) => [
      a,
      {
        maxInputTokens: a === 'FIPE_DISCOVERY' ? 0 : 8192,
        maxOutputTokens: a === 'FIPE_DISCOVERY' ? 0 : 800,
        maxAttempts: 1,
        maximumExposureUsd: a === 'FIPE_DISCOVERY' ? 0 : 0.005,
      },
    ]),
  );
  await sql(`begin;select set_config('request.headers',${lit(JSON.stringify(headers))},true);
    update public.agent_jobs set status='FAILED',completed_at=clock_timestamp() where status='QUEUED';commit;
    create unique index if not exists fixture_budget_key on public.agent_spend_budgets(budget_key);
    create unique index if not exists fixture_evidence_reservation on public.qa_agent_spend_evidence(reservation_id);
    insert into public.qa_budget_policy(singleton,enabled) values(true,true);
    insert into public.qa_financial_baseline(singleton,cutoff_at) values(true,'2020-01-01') on conflict(singleton) do update set cutoff_at=excluded.cutoff_at;
    update public.qa_execution_policy_revisions set day_usd=0.1,month_usd=10,agent_day_usd=0.1,
      profiles=profiles||${json({ jobUsd: 0.005, operationalChange: { after: { aiGate: true } }, agentSchedules: schedules, brandPlanner: { limitsByStage: limits } })};
    create table public.cert_source_fixture(agent text,brand text,mmv uuid,product text,candidate jsonb);
    create or replace function public.qa_s28j_candidates(a text,b text) returns setof jsonb language sql stable as $f$
      select c from public.cert_source_fixture f cross join lateral bootsy_planner_v2.official_candidate(a,b,(f.candidate->>'snapshotId')::uuid) c where f.agent=a and f.brand=b $f$;
    create or replace function public.qa_s28j_options(a text,b text,doc jsonb,url text) returns setof jsonb language sql stable as $f$
      select f.candidate->'option' from public.cert_source_fixture f join public.agent_source_snapshots s on s.id::text=f.candidate->>'snapshotId'
      where f.agent=a and f.brand=b and s.source_url=url $f$;
    create or replace function public.qa_s28i_candidate(a text,b text,pid text) returns jsonb language sql stable as $f$
      select candidate from public.cert_source_fixture where agent=a and brand=b and product=pid limit 1 $f$;
    create or replace function public.qa_s28b_fipe_proposal(p_mmv uuid) returns jsonb language sql stable as $f$
      select jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false,'evidenceVersion','fixture-fipe','target',jsonb_build_object('mmvId',p_mmv)) $f$;
    grant execute on function public.qa_s28_flight_reserve(uuid,timestamptz),public.qa_s28_gate_openai_send(text,uuid,text,text,boolean),
      public.qa_s28_flight_checkpoint(uuid,timestamptz,jsonb),public.qa_s28_flight_finish(uuid,timestamptz,jsonb) to service_role;
    revoke all on function public.qa_agent_spend_admit_job(uuid,text,text,numeric) from public,anon,authenticated,service_role;
    ${sync}`);
  const specs = [
    ['ENTITY_SOURCE_RESEARCH@V1', 'MM', 'PRICE_RESEARCH', 'SOURCE_MONITOR'],
    ['existing-brand@V1', 'BRAND', 'DISCOVER_MODELS', 'BRAND_CONNECTOR'],
    ['existing-mmv@V1', 'MM', 'DISCOVER_MMVS', 'BRAND_CONNECTOR'],
    ['existing-my@V1', 'MMV', 'MY', 'PRODUCT_YEAR'],
    ['existing-fipe@V1', 'MMV', 'FIPE', 'FIPE_DISCOVERY'],
    ['existing-price@V1', 'PRODUCT', 'PRICE_RESEARCH', 'PRICE_INTELLIGENCE'],
    ['existing-spec@V1', 'PRODUCT', 'SPEC_RESEARCH', 'SPEC_INTELLIGENCE'],
    ['EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1', 'MMV', 'PRICE_RESEARCH', 'PRICE_INTELLIGENCE'],
    ['EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1', 'MMV', 'SPEC_RESEARCH', 'SPEC_INTELLIGENCE'],
    ['EXISTING_DOMAIN_REVIEW@ACTIONABLE_REVIEW_V1', 'PRODUCT', 'PRICE', 'HUMAN_REVIEW'],
  ];
  const results: Row[] = [];
  for (const [index, spec] of specs.entries()) {
    const [cap, kind, goal, agent] = spec as [string, string, string, string];
    const brand = ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN'][index % 5]!;
    const mid = randomUUID(),
      mmv = randomUUID(),
      sid = randomUUID(),
      obligation = randomUUID();
    const product = String(100000 + index),
      id = kind === 'BRAND' ? brand : kind === 'MM' ? mid : kind === 'PRODUCT' ? product : mmv;
    const entity = { kind, id, brand, market: 'BR' },
      entityKey = JSON.stringify(['BR', brand, kind, id]);
    const key = JSON.stringify([entityKey, goal]),
      facts = 'facts:' + obligation,
      evidence = 'fixture-source:' + sid;
    const paid =
      agent !== 'HUMAN_REVIEW' &&
      cap !== 'ENTITY_SOURCE_RESEARCH@V1' &&
      cap !== 'existing-fipe@V1' &&
      !(cap === 'EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1' && goal === 'SPEC_RESEARCH');
    const wire = JSON.stringify({
      model: 'gpt-4.1-mini-2025-04-14',
      input: JSON.stringify({
        testOnly: true,
        officialSources: [{ snapshotId: sid, fingerprint: 'a'.repeat(64) }],
      }),
      max_output_tokens: 800,
      store: false,
    });
    const hash = createHash('sha256').update(wire).digest('hex');
    const candidate = {
      mmvId: mmv,
      productId: product,
      snapshotId: sid,
      scope: 'fixture:' + obligation,
      wire,
      hash,
      usd: 0.001904,
      option: {
        model: 'Canonical model',
        version: 'Fixture commercial trim',
        year: 2027,
        ...(agent === 'PRODUCT_YEAR' ? { mmvId: mmv } : {}),
      },
    };
    const decision = {
      state: agent === 'HUMAN_REVIEW' ? 'WAITING_HUMAN' : 'READY',
      isObligation: true,
      workRequired: true,
      policyVersion: 701,
      entity,
      goalKey: key,
      projectionKey: key,
      workKey: key + evidence,
      factsRevision: facts,
      evidenceRevision: evidence,
      financialClass: paid ? 'PREFLIGHT_REQUIRED' : 'ZERO_PROVIDER',
      capability: cap,
    };
    for (const mode of paid
      ? [
          'USAGE',
          'UNKNOWN',
          'CHECKPOINT_CRASH',
          'BLOCKED_BUDGET',
          'DRAIN_SETTLEMENT',
          ...(process.env.M42A4_CERTIFICATION === '1' ? ['DISPATCHED'] : []),
        ]
      : ['OUTCOME']) {
      const item: Row = {
        capability: cap,
        goal,
        brand,
        paid,
        mode,
        fixture: true,
        providerCalls: 0,
      };
      // Each isolated case models a fresh heartbeat; native runtime uses the actual Worker heartbeat.
      const seed = `update public.qa_runtime_worker_capabilities set last_seen_at=clock_timestamp() where boot_at='${boot}' and commit_sha='${commit}';
        insert into public.catalog_models(id,brand,market,model,status) values('${mid}','${brand}','BR','Canonical model','ACTIVE');
        insert into public.catalog_mmvs(id,model_id,brand,market,model,status,official_version_label) values('${mmv}','${mid}','${brand}','BR','Canonical model','ACTIVE','Fixture commercial trim');
        insert into public.catalog_mmv_model_years(id,mmv_id,model_year,status) values('${randomUUID()}','${mmv}',2027,'ACTIVE');
        insert into public.products(id,brand,model,version,model_year,mmv_id,is_active) values(${product},'${brand}','Canonical model','Fixture commercial trim',2027,'${mmv}',true);
        insert into public.brand_connector_targets(id,brand,market,enabled) values('${sid}','${brand}','BR',true);
        insert into public.brand_connectors(id,target_id,status,allowed_domains,source_entries) values('${sid}','${sid}','ACTIVE',array['official.invalid'],'[{"url":"https://official.invalid/fixture","type":"MODEL_PAGE"}]');
        insert into public.agent_source_snapshots(id,brand,market,source_url,http_status,content_sha256,semantic_document,observed_at) values('${sid}','${brand}','BR','https://official.invalid/fixture',200,repeat('a',64),'{"revision":"28G.1"}',clock_timestamp());
        insert into public.cert_source_fixture values('${agent}','${brand}','${mmv}','${product}',${json(candidate)});
        insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at) select '${obligation}',${lit(key)},${json(entity)},'${goal}',${json(decision)},id,clock_timestamp() from bootsy_planner_v2.ledger_frames limit 1;
        insert into bootsy_planner_v2.ledger_evaluations(frame_id,projection_key,goal_key,payload) select frame_id,goal_key,goal_key,jsonb_build_object('decision',decision,'evidence',${json([{ version: 'PLANNER_EVIDENCE_V1', entityKey, authority: 'OFFICIAL', verdict: 'VERIFIED', semanticRevision: evidence, validatedFactsRevision: facts, snapshotDigest: 'a'.repeat(64) }])}) from bootsy_planner_v2.obligations where id='${obligation}';${sync}`;
      const review = `r:=public.qa_planner_v2_execution_contract('${obligation}',1);if r->>'executor'<>'HUMAN_REVIEW' then raise exception 'CERT_REVIEW_CONTRACT_INVALID';end if;
        begin perform public.qa_planner_v2_materialize('${obligation}',1);raise exception 'CERT_HUMAN_REVIEW_CREATED_JOB';exception when others then if sqlerrm not like '%NOT_READY%' and sqlerrm not like '%NOT_A_JOB%' then raise;end if;end;`;
      const blocked = `update public.qa_execution_policy_revisions set day_usd=0;${sync}
        a:=public.qa_planner_v2_materialize('${obligation}',1);
        if a->>'admitted' is distinct from 'false' or a#>>'{admission,reason}' is distinct from 'DAY_LIMIT' then raise exception 'CERT_BUDGET_DENIAL_INVALID %',a;end if;
        if exists(select from bootsy_planner_v2.job_bindings where obligation_id='${obligation}') then raise exception 'CERT_BUDGET_DENIED_JOB_CREATED';end if;
        ${
          process.env.M42A4_CERTIFICATION === '1'
            ? `
        if not exists(select from bootsy_planner_v2.admission_outcomes where obligation_id='${obligation}' and state='WAITING_BUDGET' and recovery='BUDGET_AVAILABLE' and retry_at>clock_timestamp()) then raise exception 'M44_BUDGET_DENIAL_NOT_DURABLE';end if;
        r:=public.qa_planner_v2_materialize('${obligation}',1);
        if r->>'replayed' is distinct from 'true' or r->>'admissionOutcomeId' is distinct from a->>'admissionOutcomeId' then raise exception 'M44_BUDGET_DENIAL_REPLAY_INVALID';end if;
        update public.qa_execution_policy_revisions set day_usd=0.1;
        update bootsy_planner_v2.admission_outcomes set retry_at=clock_timestamp()-interval '1 second' where obligation_id='${obligation}';
        r:=public.qa_planner_v2_materialize('${obligation}',1);
        if r->>'admitted' is distinct from 'true' or exists(select from bootsy_planner_v2.admission_outcomes where obligation_id='${obligation}' and resolved_at is null) then raise exception 'M44_BUDGET_RECOVERY_FAILED %',r;end if;
        `
            : ''
        }r:=a;`;
      const execute = `a:=public.qa_planner_v2_materialize('${obligation}',1);
        if a->>'admitted' is distinct from 'true' then raise exception 'CERT_ADMISSION_DENIED %',a;end if;
        ${mode === 'DISPATCHED' ? `update bootsy_planner_v2.obligations set revision=revision+1,decision=jsonb_set(decision,'{state}','"DISPATCHED"') where id='${obligation}';` : ''}
        c:=public.qa_planner_v2_claim('${boot}','${commit}');jid:=(c#>>'{job,id}')::uuid;
        if jid is distinct from (a->>'jobId')::uuid then raise exception 'CERT_CLAIM_WRONG_JOB %',c;end if;
        select * into strict j from public.agent_jobs where id=jid;
        perform set_config('request.headers',(${json(headers)}||jsonb_build_object('x-bootsy-job',jid,'x-bootsy-lease',c->>'leaseToken','x-bootsy-worker-boot','${boot}','x-bootsy-worker-commit','${commit}'))::text,true);
        ${
          paid
            ? `perform set_config('role','service_role',true);perform set_config('request.method','POST',true);
          perform public.qa_s28_flight_reserve(j.id,j.claimed_at);
          gate:=public.qa_s28_gate_openai_send('${agent}',j.id,'BR:${brand}',j.input->>'hash',false);
          replay:=public.qa_s28_gate_openai_send('${agent}',j.id,'BR:${brand}',j.input->>'hash',false);
          if gate<>'ALLOWED' or replay<>'ALREADY_ATTEMPTED' then raise exception 'CERT_GATE_OR_DEDUPE_INVALID % %',gate,replay;end if;
          ${mode === 'UNKNOWN' ? '' : `perform public.qa_s28_flight_checkpoint(j.id,j.claimed_at,jsonb_build_object('diagnostic',jsonb_build_object('clientRequestId',j.id,'testOnly',true),'receipt',jsonb_build_object('id','resp_ISOLATED_CERT_${index}','model','gpt-4.1-mini-2025-04-14','input',100,'output',10,'cached',0,'assessment','')));`}
          perform set_config('role','postgres',true);perform set_config('request.method','',true);
          ${
            mode === 'DRAIN_SETTLEMENT'
              ? `
            perform bootsy_authority.cas(2,2,'ISOLATED_DRAIN_REHEARSAL_ONLY');
            update bootsy_authority.control set authority='DRAINING' where singleton;
            foreach svc in array array['WEB','WORKER','SCHEDULER','CONSUMER','AI_WORKER'] loop
              perform set_config('role',case when svc='WEB' then 'authenticated' else 'service_role' end,true);
              perform set_config('request.method','POST',true);perform set_config('request.path','/rpc/producer',true);
              perform set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}',true);
              begin perform public.qa_planner_api_pre_request();raise exception 'CERT_OLD_PRODUCER_NOT_FENCED %',svc;exception when sqlstate '55000' then denied:=denied+1;end;
              perform set_config('role','postgres',true);
            end loop;
            if denied<>5 then raise exception 'CERT_FIVE_SERVICES_NOT_FENCED';end if;
            perform set_config('role','service_role',true);perform set_config('request.path','/rpc/qa_s28_flight_finish',true);
            perform public.qa_planner_api_pre_request();
            perform public.qa_s28_flight_finish(j.id,j.claimed_at,null);
            perform set_config('role','postgres',true);perform set_config('request.method','',true);
            perform bootsy_authority.cas(3,3,'ISOLATED_ROLLBACK_NEW_EPOCH_ONLY');
            update bootsy_authority.control set authority='V1' where singleton;
            begin perform public.qa_planner_assert_v1();raise exception 'CERT_ROLLBACK_REVIVED_OLD_TOKEN';exception when sqlstate '55000' then null;end;
          `
              : mode === 'USAGE'
                ? `perform public.qa_s28_flight_finish(j.id,j.claimed_at,null);`
                : `update bootsy_planner_v2.job_leases set expires_at=greatest(claimed_at+interval '1 microsecond',clock_timestamp()-interval '1 millisecond') where job_id=j.id;perform pg_sleep(0.002);perform public.qa_planner_v2_recover(j.id);`
          }
          select jsonb_build_object('reservationState',status,'cost',actual_cost_usd) into r from public.agent_spend_reservations where job_id=j.id;
          if r->>'reservationState' is distinct from '${mode === 'UNKNOWN' ? 'UNKNOWN' : 'COMPLETED'}' or ${mode === 'UNKNOWN' ? `r->>'cost' is not null` : `(r->>'cost')::numeric is distinct from 0.000056`} then raise exception 'CERT_SETTLEMENT_INVALID %',r;end if;
          r:=r||jsonb_build_object('gate',gate,'replay',replay,'usage','SIMULATED_USAGE_NO_PROVIDER','fencedServices',denied);`
            : cap === 'existing-fipe@V1'
              ? `rid:=gen_random_uuid();insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary) values(rid,'FIPE_DISCOVERY','COMPLETED','BR','${brand}','parallelum-v2',jsonb_build_object('jobId',j.id,'mmvId','${mmv}'),'{"requests":1,"testOnly":true,"matches":0}');r:=public.qa_planner_v2_finish_run(j.id,(c->>'leaseToken')::uuid,'${boot}','${commit}',rid);`
              : `context:=public.qa_m41_entity_research_context(j.id,j.claimed_at);perform public.qa_m41_entity_research_checkpoint(j.id,j.claimed_at,jsonb_build_object('version','ENTITY_SOURCE_RESEARCH_V1','request',context->'request','providerCalls',0,'costUsd',0,'satisfiesCoverage',false,'applicationAuthorized',false,'outcome','SOURCE_UNAVAILABLE','observations','[]'::jsonb));r:=public.qa_planner_v2_finish(j.id,(c->>'leaseToken')::uuid,'${boot}','${commit}');`
        }
        if exists(select from bootsy_planner_v2.obligations where id='${obligation}' and decision->>'state'='SATISFIED') then raise exception 'CERT_FALSE_SATISFIED';end if;`;
      try {
        const out =
          await sql(`begin;select set_config('request.headers',${lit(JSON.stringify(headers))},true);${seed}
          do $cert$ declare a jsonb;c jsonb;j public.agent_jobs;jid uuid;rid uuid;r jsonb;context jsonb;gate text;replay text;svc text;denied integer:=0;
          begin ${mode === 'BLOCKED_BUDGET' ? blocked : agent === 'HUMAN_REVIEW' ? review : execute} perform set_config('qa.cert.receipt',coalesce(r,'{}')::text,true);end $cert$;
          select current_setting('qa.cert.receipt')::jsonb;rollback;`);
        Object.assign(item, { status: 'PASS', receipt: JSON.parse(out.split('\n').at(-1)!) });
      } catch (error) {
        Object.assign(item, {
          status: 'FAIL',
          error: error instanceof Error ? error.message : String(error),
        });
      }
      results.push(item);
    }
  }
  return {
    version: 'M42A2_EXECUTION_CERTIFICATION_V1',
    isolated: true,
    network: 'none',
    qaConnections: 0,
    providerCalls: 0,
    results,
    passed: results.filter((r) => r.status === 'PASS').length,
    failed: results.filter((r) => r.status === 'FAIL').length,
    limits: [
      'Each capability case is one transaction rolled back in network-none PostgreSQL.',
      'Source adapters and usage are explicit fixtures; financial function bodies are unchanged QA definitions.',
      'Authority replacement exists only in the disposable harness. A failed contract is NO-GO.',
    ],
  };
}
