-- QA only. Preserve queue identity and audit on a bounded FIPE recovery.
create or replace function public.qa_s28_advance_fipe_batch(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare
  item jsonb; receipt jsonb; proposal jsonb; response jsonb; outcomes jsonb:='[]';
  approval text:=p.profiles#>>'{fipePilot,approval}';
  actor uuid:=(p.profiles#>>'{fipePilot,actorId}')::uuid;
  prior public.agent_jobs; recover public.agent_jobs; outcome text; scope_id text;
begin
  if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  then return; end if;
  for item in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
    scope_id:=item->>'mmvId';
    select * into prior from public.agent_jobs j where j.job_type='FIPE_DISCOVERY'
      and j.input#>>'{s28Planner,batchApproval}'=approval and j.input->>'mmvId'=scope_id;
    if prior.id is not null then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'jobId',prior.id,
        'outcome',prior.status,'runId',prior.run_id,'error',prior.error));
      continue;
    end if;
    receipt:=public.qa_s28b_fipe_proposal(scope_id::uuid);
    outcome:=case
      when receipt is null or not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false) then 'SCOPE_CHANGED'
      when receipt->>'reviewBlocked' is distinct from 'false' then 'REVIEW_BLOCKED'
      when receipt->>'eligibility' is distinct from 'ELIGIBLE' then 'NO_LONGER_ELIGIBLE'
      when receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion' then 'STALE_EVIDENCE'
    end;
    if outcome is null then
      -- Reuse the same job for at most one recovery across approved batches.
      -- Generic errors and already recorded runs cannot be safely replayed.
      select j.* into recover from public.agent_jobs j
      where j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.status='FAILED' and j.run_id is null
        and j.input->>'allowMyFallback'='false'
        and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
        and j.input#>>'{s28Planner,attempts}'='1'
        and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||(item->>'evidenceVersion'))
        and j.error->>'code' in ('FIPE_HTTP_502','FIPE_HTTP_503','FIPE_HTTP_504','FIPE_REQUEST_TIMEOUT','FIPE_NETWORK_TRANSIENT')
        and exists(select from public.qa_execution_policy_revisions old
          cross join lateral jsonb_array_elements(old.profiles#>'{fipePilot,outcomes}') as previous(entry)
          where old.profiles#>>'{fipePilot,approval}'=j.input#>>'{s28Planner,batchApproval}'
            and old.profiles#>>'{fipePilot,status}'='CLOSED'
            and previous.entry->>'jobId'=j.id::text and previous.entry->>'outcome'='FAILED')
        and not exists(select from public.agent_spend_reservations a where a.job_id=j.id)
        and not exists(select from public.agent_runs ar where ar.input->>'jobId'=j.id::text)
      for update;
      if found then
        update public.agent_jobs j set status='QUEUED',claimed_at=null,completed_at=null,updated_at=now(),
          error=null,input=jsonb_set(j.input,'{s28Planner}',(j.input->'s28Planner')||jsonb_build_object(
            'batchApproval',approval,'policyRevision',p.version,'attempts',2,'actorId',actor,
            'recovery',jsonb_build_object('previousApproval',j.input#>>'{s28Planner,batchApproval}',
              'failedAt',j.completed_at,'error',j.error)))
        where j.id=recover.id;
        return;
      end if;
      proposal:=jsonb_build_array(jsonb_build_object(
        'agent','FIPE_DISCOVERY','market','BR','state','READY','priority',
        p.profiles#>>'{brandPlanner,priorityByStage,FIPE_DISCOVERY}','reason','AUTHORIZED_FIPE_BATCH',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),
        'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',item->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
      response:=public.qa_s28b_materialize_fipe(p.version,proposal,actor,false);
      outcome:=response#>>'{outcomes,0,outcome}';
      if outcome='MATERIALIZED' then return; end if;
      if outcome is null then raise exception 'FIPE_BATCH_MATERIALIZATION_RESULT_MISSING'; end if;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'outcome',outcome));
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    jsonb_set(p.profiles,'{fipePilot}',p.profiles->'fipePilot'||jsonb_build_object(
      'status','CLOSED','outcomes',outcomes,'closedAt',clock_timestamp())),
    actor,'FIPE determinístico: fechamento automático do escopo autorizado');
end $$;
