import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44Cas(sql: (q: string) => Promise<string>) {
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101150153_qa_planner_v2_m42a4_release_cas.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  for (const role of ['service_role', 'authenticated', 'anon']) {
    await assert.rejects(
      sql(
        `begin;set local role ${role};select bootsy_authority.cas('V1',1,1,'DRAINING','isolated administrative proof');rollback;`,
      ),
      /permission denied/u,
    );
  }
  const result = await sql(`begin;
    -- Initial state only is a fixture. All four subsequent changes use the release CAS.
    update bootsy_authority.control set authority='V1',epoch=1,revision=1;
    do $test$ declare r jsonb;before_finance text;begin
      select md5(coalesce(string_agg(to_jsonb(x)::text,'' order by id),'')) into before_finance from public.agent_spend_reservations x;
      r:=bootsy_authority.cas('V1',1,1,'DRAINING','isolated V1 drain preparation');
      if r->>'epoch'<>'2' then raise exception 'M44_CAS_WRONG_EPOCH';end if;
      begin perform bootsy_authority.cas('V1',1,1,'DRAINING','stale controller must lose');raise exception 'M44_CAS_STALE_ACCEPTED';
        exception when serialization_failure then null;end;
      r:=bootsy_authority.cas('DRAINING',2,2,'V2','isolated V2 candidate operation');
      r:=bootsy_authority.cas('V2',3,3,'DRAINING','isolated rollback drain preparation');
      r:=bootsy_authority.cas('DRAINING',4,4,'V1','isolated rollback epoch five');
      if r->>'authority'<>'V1' or r->>'epoch'<>'5' or r->>'revision'<>'5' then raise exception 'M44_ROLLBACK_FAILED';end if;
      if (select count(*) from bootsy_authority.transitions where revision between 2 and 5)<>4 then raise exception 'M44_TRANSITION_AUDIT_MISSING';end if;
      if before_finance is distinct from (select md5(coalesce(string_agg(to_jsonb(x)::text,'' order by id),'')) from public.agent_spend_reservations x) then raise exception 'M44_FINANCIAL_HISTORY_MUTATED';end if;
      perform set_config('m44.cas',r::text,true);
    end $test$;select current_setting('m44.cas');rollback;`);
  const receipt = JSON.parse(result.split('\n').at(-1)!);
  assert.equal(receipt.epoch, 5);
  return {
    version: 'M44_CAS_V1',
    isolated: true,
    managementContract: 'bootsy_authority.cas(text,bigint,bigint,text,text)',
    adminRole: 'postgres',
    deniedRoles: ['service_role', 'authenticated', 'anon'],
    transitions: 4,
    staleCasRejected: true,
    rollback: receipt,
    financialHistoryUnchanged: true,
    qaConnections: 0,
    limitation: 'SQL administrative path; image service proof is recorded separately.',
  };
}
