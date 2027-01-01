-- Preserve scheduled idle on a first negative observation.
do $guard$ begin if md5(pg_get_functiondef('bootsy_planner_v2.inspect_one_execution_evidence()'::regprocedure))<>'735885ce3afc9b3d1f6e043dff3a58f6' then raise exception 'M42A1_EVIDENCE_IDLE_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION bootsy_planner_v2.inspect_one_execution_evidence()
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare o bootsy_planner_v2.obligations;p public.qa_execution_policy_revisions;j public.agent_jobs;
 old_state text;old_hash text;why text;st text:='WAITING_EVIDENCE';proof jsonb;digests text[];source_time timestamptz;rev text;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select a.* into o from bootsy_planner_v2.obligations a join bootsy_planner_v2.execution_contracts r on r.capability=a.decision->>'capability'
 left join bootsy_planner_v2.execution_evidence e on e.goal_key=a.goal_key
 where a.decision->>'workRequired'='true' and a.decision->>'isObligation'='true'
  and a.decision->>'financialClass'='PREFLIGHT_REQUIRED'
  and a.decision->>'state' in ('READY','WAITING_EVIDENCE','RETRY_WAIT','WAITING_SCHEDULE','WAITING_BUDGET')
  and p.profiles#>>array['brandControls',public.qa_s28f_key(a.entity_ref->>'brand'),'enabled']='true'
  and (e.goal_key is null or e.facts_revision is distinct from a.decision->>'factsRevision' or e.next_at<=clock_timestamp())
 order by e.checked_at nulls first,a.goal_key limit 1 for update of a skip locked;
 if not found then return false;end if;
 select state,candidate_hash into old_state,old_hash from bootsy_planner_v2.execution_evidence where goal_key=o.goal_key;
 begin
  j:=bootsy_planner_v2.read_candidate_request(o,p);
  select array_agg(distinct s.content_sha256),min(s.observed_at) into digests,source_time
  from public.agent_source_snapshots s where s.market=j.market and public.qa_s28f_key(s.brand)=public.qa_s28f_key(j.brand)
   and s.http_status=200 and s.content_sha256 ~ '^[a-f0-9]{64}$'
   and s.observed_at>clock_timestamp()-interval '7 days' and s.observed_at<=clock_timestamp()
   and public.qa_commercial_url_allowed(j.brand,s.source_url)
   and (s.id::text=j.input->>'snapshotId' or s.id::text=j.input#>>'{panel,id}'
    or exists(select from jsonb_array_elements(coalesce(((((j.input->>'wire')::jsonb)->>'input')::jsonb)->'officialSources','[]')) x
     where x->>'snapshotId'=s.id::text and x->>'fingerprint'=s.content_sha256));
  if digests is null then raise exception 'V2_OFFICIAL_SNAPSHOT_INTEGRITY_REQUIRED';end if;
  rev:=concat('EXECUTION:',j.input->>'scope',':',j.input->>'hash');
  proof:=jsonb_build_object('version','PLANNER_EVIDENCE_V1','semanticRevision',rev,
   'reference',concat('official-request:',j.input->>'hash'),
   'entityKey',bootsy_planner_v2.canonical_json(jsonb_build_array(o.entity_ref->>'market',o.entity_ref->>'brand',o.entity_ref->>'kind',o.entity_ref->>'id')),
   'goals',jsonb_build_array(o.goal),'validatedFactsRevision',o.decision->>'factsRevision','authority','OFFICIAL',
   'snapshotDigest',digests[1],'verifier','BOUNDED_OFFICIAL_INVESTIGATION_V1','verdict','VERIFIED',
   'applicableModelYears',null,'validFrom',source_time,'validUntil',source_time+interval '7 days',
   'purpose','INVESTIGATION_NOT_APPLICATION','applicationAuthorized',false);
  st:='REQUEST_READY';why:='BOUNDED_OFFICIAL_INVESTIGATION_VERIFIED';
 exception when others then
  why:=case when sqlerrm ~ '^V2_[A-Z0-9_]+$' then sqlerrm else 'V2_EVIDENCE_INSPECTION_FAILED' end;
 end;
 insert into bootsy_planner_v2.execution_evidence(goal_key,facts_revision,evidence_revision,proof,state,reason,candidate_hash,checked_at,next_at)
 values(o.goal_key,o.decision->>'factsRevision',rev,proof,st,why,j.input->>'hash',clock_timestamp(),clock_timestamp()+interval '5 minutes')
 on conflict(goal_key) do update set facts_revision=excluded.facts_revision,evidence_revision=excluded.evidence_revision,
 proof=excluded.proof,state=excluded.state,reason=excluded.reason,candidate_hash=excluded.candidate_hash,
 checked_at=excluded.checked_at,next_at=excluded.next_at;
 -- Negative observations do not wake their own collector. Positive semantic changes do.
 return coalesce((st='REQUEST_READY' and (old_state is distinct from st or old_hash is distinct from j.input->>'hash'))
  or (old_state='REQUEST_READY' and st<>'REQUEST_READY'),false);
end $function$

