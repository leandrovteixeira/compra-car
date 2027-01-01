import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';

export async function certifyM44FipeContext(
  sql: (q: string) => Promise<string>,
  nativeInput = false,
) {
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101211504_qa_planner_v2_m42a4_fipe_context_readiness.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  if (!nativeInput)
    return {
      version: 'M44_FIPE_CONTEXT_SQL_V1',
      ddlInstalled: true,
      canonicalCases: 0,
      nativeCertification: 'SEPARATE_NATIVE_RUNTIME_REQUIRED',
    };
  const entity = {
    kind: 'MMV',
    id: '1e61c710-60c5-4936-8cac-b3933e1b8f04',
    brand: 'GWM',
    market: 'BR',
  };
  const key = JSON.stringify([JSON.stringify(['BR', 'GWM', 'MMV', entity.id]), 'FIPE']);
  const id = randomUUID();
  const literal = (value: unknown) =>
    "'" + JSON.stringify(value).replaceAll("'", "''") + "'::jsonb";
  const result = await sql(`begin;
   set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';
   update bootsy_planner_v2.obligations set decision=jsonb_set(decision,'{isObligation}','false');
   insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at)
    select '${id}',${literal(key)}#>>'{}',${literal(entity)},'FIPE',jsonb_build_object(
     'state','READY','isObligation',true,'workRequired',true,'workKey','${id}',
     'capability','existing-fipe@V1','financialClass','ZERO_PROVIDER','entity',${literal(entity)},
     'policyVersion',701,'factsRevision','native-fipe-context-probe','evidenceRevision','UNMAPPED'),id,clock_timestamp()
    from bootsy_planner_v2.ledger_frames order by created_at desc limit 1
    on conflict(goal_key) do update set decision=excluded.decision,frame_id=excluded.frame_id;
   do $test$ declare e bootsy_planner_v2.execution_evidence;o bootsy_planner_v2.obligations;p public.qa_execution_policy_revisions;
    j public.agent_jobs;n bigint;begin
    select count(*) into n from public.agent_jobs;
    perform bootsy_planner_v2.inspect_one_execution_evidence();
    select * into strict e from bootsy_planner_v2.execution_evidence where goal_key=${literal(key)}#>>'{}';
    if e.state<>'REQUEST_READY' or e.evidence_revision not like 'FIPE_CONTEXT:%'
     or e.proof->>'authority'<>'UNKNOWN' or e.proof->>'verdict'<>'UNVERIFIED'
     or e.proof->>'applicationAuthorized'<>'false' then raise exception 'M44_FIPE_CONTEXT_NOT_READY_WITHOUT_OFFICIAL_CLAIM %',to_jsonb(e);end if;
    select * into strict o from bootsy_planner_v2.obligations where goal_key=e.goal_key;
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    o.decision:=jsonb_set(o.decision,'{evidenceRevision}',to_jsonb(e.evidence_revision));
    j:=bootsy_planner_v2.build_execution_job(o,p);
    if j.job_type<>'FIPE_DISCOVERY' or j.input->>'maximumProviderCalls'<>'0' or j.input->>'maximumUsd'<>'0'
     or j.input#>>'{s28Planner,evidenceVersion}' is distinct from e.proof->>'requestEvidenceVersion'
     then raise exception 'M44_FIPE_CONTEXT_REQUEST_MISMATCH';end if;
    o.decision:=jsonb_set(o.decision,'{evidenceRevision}',to_jsonb('FIPE_CONTEXT:'||repeat('0',64)));
    begin perform bootsy_planner_v2.build_execution_job(o,p);raise exception 'M44_FIPE_STALE_CONTEXT_ACCEPTED';
    exception when sqlstate 'P0001' then if sqlerrm<>'V2_FIPE_CANONICAL_READINESS_REQUIRED' then raise;end if;end;
    if (select count(*) from public.agent_jobs)<>n then raise exception 'M44_FIPE_INSPECTION_MATERIALIZED_WORK';end if;
   end $test$;
   select jsonb_build_object('contextReady',true,'staleContextRejected',true,'officialEvidenceClaimed',false,
    'jobsCreated',0,'providerCalls',0);rollback;`);
  const receipt = JSON.parse(result.split('\n').at(-1)!);
  assert.equal(receipt.staleContextRejected, true);
  return {
    version: 'M44_FIPE_CONTEXT_SQL_V1',
    ddlInstalled: true,
    canonicalCases: 3,
    receipt,
    rolledBack: true,
    qaConnections: 0,
  };
}
