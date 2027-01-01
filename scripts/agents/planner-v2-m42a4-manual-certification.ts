import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

export async function certifyM44Manual(sql: (q: string) => Promise<string>) {
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-manual-originals.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-paid-plan-original.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101151845_qa_planner_v2_m42a4_manual_facts.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const mm = randomUUID(),
    mmv = randomUUID();
  const result = await sql(`begin;
    update bootsy_authority.control set authority='DRAINING',epoch=6,revision=6;
    select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"DRAINING","x-bootsy-epoch":"6"}',true);
    insert into public.catalog_models(id,brand,market,model,status) values('${mm}','GWM','BR','Ora 5','ACTIVE');
    insert into public.catalog_mmvs(id,model_id,brand,market,model,status,official_version_label) values('${mmv}','${mm}','GWM','BR','Ora 5','ACTIVE','BEV58');
    insert into public.products(id,brand,model,version,model_year,mmv_id,is_active) values(1173,'GWM','Ora 5','BEV58',2027,'${mmv}',true);
    do $test$ declare actor uuid;r jsonb;again jsonb;before_jobs int;events int;begin
      select id into strict actor from public.profiles where role='admin' and status='active' limit 1;
      select count(*) into before_jobs from public.agent_jobs;
      perform set_config('request.method','POST',true);
      perform set_config('request.path','/rpc/qa_request_fipe_with_reference',true);
      perform set_config('role','service_role',true);
      perform public.qa_planner_api_pre_request();
      r:=public.qa_request_fipe_with_reference(1173,'96018-7',actor,'GWM Ora 05 / MY2027 Eletrico / dezembro 2026');
      again:=public.qa_request_fipe_with_reference(1173,'096018-7',actor,'GWM Ora 05 / MY2027 Eletrico / dezembro 2026');
      if r->>'requestId' is distinct from again->>'requestId' or r->'jobId'<>'null'::jsonb or r->>'status'<>'INVESTIGATING' then raise exception 'M44_MANUAL_RECEIPT_INVALID';end if;
      perform set_config('role','none',true);
      select count(*) into events from bootsy_planner_v2.outbox where source_table='manual_intents' and source_key::jsonb->>'id'=r->>'requestId';
      if events<>1 then raise exception 'M44_MANUAL_NOISE_OR_LOSS %',events;end if;
      if (select count(*) from public.agent_jobs)<>before_jobs then raise exception 'M44_MANUAL_CREATED_UNBOUND_JOB';end if;
      if not exists(select from bootsy_planner_v2.manual_intents where id=(r->>'requestId')::uuid
       and payload#>>'{operatorOfficialReferences,0,verifiedByWorker}'='false' and payload->>'code'='096018-7') then raise exception 'M44_MANUAL_EVIDENCE_LOST';end if;
      perform set_config('m44.manual.receipt',r::text,true);
    end $test$;select current_setting('m44.manual.receipt');rollback;`);
  const receipt = JSON.parse(result.split('\n').at(-1)!);
  assert.equal(receipt.jobId, null);
  return {
    version: 'M44_MANUAL_FACT_V1',
    isolated: true,
    role: 'service_role',
    authority: 'DRAINING/6',
    durableRequest: true,
    deduplicatedNormalizedCode: true,
    attributedReferenceUnverified: true,
    unboundJobs: 0,
    receipt,
    limitation: 'SQL factual boundary; Web process evidence is recorded separately.',
  };
}
