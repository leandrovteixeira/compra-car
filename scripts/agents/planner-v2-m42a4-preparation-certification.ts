import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';

/** Transactional fault injection complements, and does not replace, the native Worker receipt. */
export async function certifyM44PreparationDenials(
  sql: (q: string) => Promise<string>,
  isolatedGuard = '',
) {
  if (isolatedGuard)
    assert.ok(isolatedGuard.includes('V2_STALE_PRODUCER'), 'EXPLICIT_ISOLATED_GUARD_REQUIRED');
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101202044_qa_planner_v2_m42a4_preparation_denials.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const id = randomUUID();
  const output = await sql(`begin;${isolatedGuard};
    set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';
    update bootsy_planner_v2.obligations set decision=jsonb_set(decision,'{isObligation}','false');
    create or replace function bootsy_planner_v2.prepare_job(p_id uuid,p_revision bigint) returns public.agent_jobs
      language plpgsql security definer set search_path='' as $injected$ begin raise exception 'V2_FIPE_CANONICAL_READINESS_REQUIRED';end $injected$;
    do $test$ declare template bootsy_planner_v2.obligations;a jsonb;b jsonb;f uuid;rev bigint;jobs bigint;reservations bigint;begin
      select * into strict template from bootsy_planner_v2.obligations limit 1;
      select id into strict f from bootsy_planner_v2.ledger_frames where status='COMPLETE' and metadata->>'authority'='V2' and metadata->>'epoch'='2' order by created_at desc limit 1;
      update bootsy_planner_v2.shadow_cycle set id=f,phase='COMPLETE',authority='V2',epoch=2 where singleton;
      insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at)
       values('${id}','${id}',template.entity_ref,template.goal,template.decision||jsonb_build_object(
        'state','READY','isObligation',true,'workKey','preparation-${id}','factsRevision','preparation-original'),f,clock_timestamp());
      select count(*) into jobs from public.agent_jobs;select count(*) into reservations from public.agent_spend_reservations;
      a:=public.qa_planner_v2_materialize('${id}',1);b:=public.qa_planner_v2_materialize('${id}',1);
      if a->>'admitted'<>'false' or a->>'state'<>'RETRY_WAIT' or a#>>'{admission,reason}'<>'V2_FIPE_CANONICAL_READINESS_REQUIRED'
       or a#>>'{admission,financialPreflightExecuted}'<>'false' or a->>'admissionOutcomeId' is distinct from b->>'admissionOutcomeId'
       or a->>'retryAt' is distinct from b->>'retryAt' or b->>'replayed'<>'true' then raise exception 'M44_PREPARATION_DENIAL_NOT_DURABLE % %',a,b;end if;
      insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id)
       select event_id,entity_key,entity_revision,f from bootsy_planner_v2.outbox on conflict do nothing;
      if public.qa_planner_v2_next_ready()->'targets'<>'[]'::jsonb then raise exception 'M44_DENIED_TARGET_STARVATION';end if;
      update bootsy_planner_v2.obligations set revision=revision+1,decision=jsonb_set(decision,'{factsRevision}','"preparation-changed"') where id='${id}' returning revision into rev;
      b:=public.qa_planner_v2_materialize('${id}',rev);
      if a->>'admissionOutcomeId'=b->>'admissionOutcomeId' then raise exception 'M44_CHANGED_FACTS_NOT_REEVALUATED';end if;
      if (select count(*) from public.agent_jobs)<>jobs or (select count(*) from public.agent_spend_reservations)<>reservations
       then raise exception 'M44_PREPARATION_DENIAL_CREATED_WORK';end if;
    end $test$;
    create or replace function bootsy_planner_v2.prepare_job(p_id uuid,p_revision bigint) returns public.agent_jobs
      language plpgsql security definer set search_path='' as $injected$ begin raise exception 'V2_REQUEST_INTEGRITY_REQUIRED';end $injected$;
    do $test$ begin
      begin perform public.qa_planner_v2_materialize('${id}',2);raise exception 'M44_INTEGRITY_ERROR_SWALLOWED';
      exception when sqlstate 'P0001' then if sqlerrm<>'V2_REQUEST_INTEGRITY_REQUIRED' then raise;end if;end;
      if (select count(*) from bootsy_planner_v2.admission_outcomes where obligation_id='${id}')<>2 then raise exception 'M44_INTEGRITY_ERROR_MISCLASSIFIED';end if;
    end $test$;
    select jsonb_build_object('negativePersisted',true,'sameReceiptOnReplay',true,'newFactsReevaluated',true,
      'selectorSkipsDeniedTarget',true,'integrityErrorPropagated',true,'jobsCreated',0,'reservationsCreated',0);rollback;`);
  const receipt = JSON.parse(output.split('\n').at(-1)!);
  assert.equal(receipt.integrityErrorPropagated, true);
  return {
    version: 'M44_PREPARATION_DENIAL_SQL_V1',
    receipt,
    qaConnections: 0,
    providerCalls: 0,
    rolledBack: true,
  };
}
