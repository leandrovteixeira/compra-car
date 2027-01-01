import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

/** Shared selector/factory proof in the disposable database; not a service-binary receipt. */
export async function certifyM44Recovery(sql: (q: string) => Promise<string>, headers: string) {
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-evidence-originals.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101145204_qa_planner_v2_m42a4_operational_recovery.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const id = randomUUID();
  const result = await sql(`begin;${headers}
    do $test$ declare template bootsy_planner_v2.obligations; f uuid; a jsonb; ready jsonb; rev bigint;n int;scan int;begin
      select * into strict template from bootsy_planner_v2.obligations where decision->>'capability'='ENTITY_SOURCE_RESEARCH@V1' limit 1;
      select id into strict f from bootsy_planner_v2.ledger_frames where status='COMPLETE' and metadata->>'authority'='V2' and metadata->>'epoch'='2' order by created_at desc limit 1;
      update bootsy_planner_v2.shadow_cycle set id=f,phase='COMPLETE',authority='V2',epoch=2 where singleton;
      insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at)
       values('${id}','${id}',template.entity_ref,template.goal,
        template.decision||jsonb_build_object('state','READY','workKey','m44-${id}'),f,clock_timestamp());
      insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id)
       select o.event_id,o.entity_key,o.entity_revision,f from bootsy_planner_v2.outbox o on conflict do nothing;
      a:=public.qa_planner_v2_materialize('${id}',1);
      if a->>'admitted' is distinct from 'true' then raise exception 'M44_INITIAL_ADMISSION_REQUIRED %',a;end if;
      for n in 1..4 loop
        update bootsy_planner_v2.obligations set revision=revision+1,
          decision=jsonb_set(decision,'{factsRevision}',to_jsonb('m44-facts-'||n)) where id='${id}' returning revision into rev;
        for scan in 1..8 loop
          perform bootsy_planner_v2.reconcile_admitted(4);
          exit when bootsy_planner_v2.was_cancelled_admission((a->>'jobId')::uuid);
        end loop;
        if not bootsy_planner_v2.was_cancelled_admission((a->>'jobId')::uuid) then raise exception 'M44_RECOVERY_CURSOR_STARVED';end if;
        ready:=public.qa_planner_v2_next_ready();
        if ready->>'reason' is distinct from 'RECONCILIATION_REQUIRED' then raise exception 'M44_UNCONSUMED_FACT_DISPATCH %',ready;end if;
        insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id)
         select o.event_id,o.entity_key,o.entity_revision,f from bootsy_planner_v2.outbox o on conflict do nothing;
        ready:=public.qa_planner_v2_next_ready();
        if ready#>>'{targets,0,id}' is distinct from '${id}' then raise exception 'M44_READY_RETRY_ORPHAN %',ready;end if;
        a:=public.qa_planner_v2_materialize('${id}',rev);
        if a->>'admitted' is distinct from 'true' then raise exception 'M44_RETRY_NOT_ADMITTED %',a;end if;
      end loop;
      perform set_config('m44.result',jsonb_build_object('admissions',
        (select count(*) from bootsy_planner_v2.job_bindings where obligation_id='${id}'),
        'leases',(select count(*) from bootsy_planner_v2.job_leases l join bootsy_planner_v2.job_bindings b on b.job_id=l.job_id where b.obligation_id='${id}'))::text,true);
    end $test$;select current_setting('m44.result');rollback;`);
  const receipt = JSON.parse(result.split('\n').at(-1)!);
  assert.deepEqual(receipt, { admissions: 5, leases: 0 });
  return {
    version: 'M44_RECOVERY_V1',
    isolated: true,
    actualProviderCalls: 0,
    proof: 'NEXT_READY_AND_FACTORY_USE_THE_SAME_RETRY_PREDICATE',
    ...receipt,
  };
}
