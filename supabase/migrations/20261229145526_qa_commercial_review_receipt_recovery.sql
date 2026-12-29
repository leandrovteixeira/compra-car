-- Honor the existing evidence excerpt contract; full text remains in artifacts/metadata.
CREATE OR REPLACE FUNCTION public.qa_commercial_stage_evidence(j agent_jobs, rid uuid, sid uuid, artifact_sha text, e jsonb, recon jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare fid uuid;existing uuid;key text;subject jsonb;proposal jsonb;pid bigint;pr public.products;
kind text;model_label text;result jsonb;
begin
  if e->>'kind' in ('MSRP','PROMOTIONAL') and (e->>'amount')::numeric between 20000 and 5000000
   and (e->>'validTo' is null or (e->>'validTo')::date >= (now() at time zone 'America/Sao_Paulo')::date) then
   if jsonb_array_length(recon->'candidateProductIds')=1 and recon->>'status'='PRICE_CANDIDATE' then
    select prd.* into pr from public.products prd where prd.id::text=recon#>>'{candidateProductIds,0}' and prd.is_active
     and prd.mmv_id is not null and public.qa_s28f_key(prd.brand)=public.qa_s28f_key(j.brand)
     and (e->>'modelYear' is null or prd.model_year::text=e->>'modelYear');
    pid:=pr.id;
   end if;
   if pid is not null and exists(select from public.vw_current_product_public_prices v
    where v.product_id=pid and v.amount=(e->>'amount')::numeric) then kind:='UNCHANGED_CONFIRMED_PRICE';
   else
    select mdl.model into model_label from public.products mdl
     where public.qa_s28f_key(mdl.brand)=public.qa_s28f_key(j.brand)
     and position(upper(mdl.model) in upper(e->>'identityText'))>0 order by length(mdl.model) desc limit 1;
    kind:=case when pid is null then case when recon->>'status'='PRICE_CANDIDATE'
     and jsonb_array_length(recon->'mmvIds')=1 then 'NEW_PRICE' else 'AMBIGUOUS_MMV' end else
     case when exists(select from public.product_public_prices where product_id=pid and status='published')
      then 'PRICE_CHANGE' else 'NEW_PRICE' end end;
    subject:=case when pid is null then jsonb_build_object('brand',j.brand,'model',model_label,
     'officialVersionLabel',e->>'versionHint','modelYear',e->'modelYear','mmvId',case when kind='NEW_PRICE' then recon#>'{mmvIds,0}' end,
     'candidateProductIds',recon->'candidateProductIds') else
     jsonb_build_object('productId',pid::text,'mmvIdentity',pr.mmv_id,'mmvId',pr.mmv_id,
      'brand',pr.brand,'model',pr.model,'officialVersionLabel',pr.version,'modelYear',e->'modelYear') end;
    proposal:=case when kind='AMBIGUOUS_MMV' then null else jsonb_build_object('amount',e->>'amount','currencyCode','BRL',
     'priceType','msrp','startsOn',e->'validFrom','endsOn',e->'validTo','commercialConditions',e->>'conditions',
     'manufacturerAdvertised',true,'workflowStatus','needs_review','publicationBlocked',true,
     'applicabilityReason',recon->>'reason') end;
    if pid is not null and e->>'modelYear' is not null then
     result:=public.qa_s28h_record_price(pr,jsonb_build_object('id',sid,'source_url',e->>'sourceUrl',
       'observed_at',e->>'capturedAt','v',jsonb_build_object('excerpt',concat_ws(' ',e->>'identityText','BRL '||(e->>'amount'),e->>'excerpt'),'locator',e->>'locator')),rid,proposal);
     return (result->>'finding')::uuid;
    end if;
    key:=encode(sha256(convert_to(jsonb_build_array('COMMERCIAL_SOURCE_V1',j.brand,subject,
     e->>'amount',e->>'kind',e->'validFrom',e->'validTo',e->>'conditions')::text,'UTF8')),'hex');
    select f.id into existing from public.agent_findings f where f.fingerprint=key order by created_at limit 1;
    if existing is null and model_label is not null then
     fid:=gen_random_uuid();
     insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,proposal,payload,confidence)
     values(fid,rid,kind,key,coalesce(pid::text,concat_ws(':',j.brand,model_label,e->>'versionHint')),
      left(concat_ws(' ',j.brand,model_label,coalesce(pr.version,e->>'versionHint'),'preço oficial candidato'),220),true,
      subject,proposal,jsonb_build_object('sourceSnapshotId',sid,'commercialEvidence',e,'reconciliation',recon,
       'automaticPublication',false,'reasonCode',recon->>'reason'),(e->>'confidence')::numeric);
    else fid:=existing;end if;
    if fid is not null then
     insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
     values(gen_random_uuid(),fid,case when e->>'method'='PDF' then 'TECHNICAL_SHEET' else 'MODEL_PAGE' end,e->>'sourceUrl',left(e->>'excerpt',1000),e->>'fingerprint',
      jsonb_build_object('sourceSnapshotId',sid,'artifactSha256',artifact_sha,'locator',e->>'locator',
       'conditions',e->>'conditions','method',e->>'method','modelYear',e->'modelYear'),(e->>'capturedAt')::timestamptz)
     on conflict(finding_id,evidence_fingerprint) do nothing;
    end if;
   end if;
  end if;

 return fid;
end $function$;

-- Retry only failed scopes after the storage strategy revision, retaining their audit trail.
CREATE OR REPLACE FUNCTION public.qa_s28_paid_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b text;j public.agent_jobs;fingerprint text;begin
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"STALE_COMMERCIAL_POLICY"}'
  where status='QUEUED' and input->>'provider'='commercial-source' and input->>'revision' is distinct from p.version::text;
 if p.paused or p.mode<>'SUPERVISED' or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  if public.qa_s28_brand_policy_reason(p,b,'PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  fingerprint:=md5(jsonb_build_array('COMMERCIAL_SOURCE_V1',b,
   (select c.fingerprint from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=b),
   (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version) order by id) from public.products
    where is_active and public.qa_s28f_key(brand)=b),
   (select max(confirmed_at) from public.agent_source_change_events ev where ev.market='BR'
    and public.qa_s28f_key(ev.brand)=b and ev.confirmation_status='CONFIRMED'))::text);
  if exists(select from public.agent_jobs prior where prior.input->>'provider'='commercial-source' and prior.brand=b
   and (prior.status in ('RUNNING','QUEUED') or
    (prior.status<>'FAILED' and prior.input#>>'{sourceMonitorReceipt,outcome}' is distinct from 'EXTRACTION_FAILED'
      and prior.input->>'evidenceVersion'=fingerprint and prior.created_at>now()-interval '6 hours')
    or ((prior.status='FAILED' or prior.input#>>'{sourceMonitorReceipt,outcome}'='EXTRACTION_FAILED')
      and prior.input->>'reviewStorageRevision'='EXCERPT_1000_V1' and prior.created_at>now()-interval '1 hour'))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SOURCE_MONITOR';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','commercial-source','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceVersion',fingerprint,'reviewStorageRevision','EXCERPT_1000_V1','retryOfJob',
    (select prior.id from public.agent_jobs prior where prior.brand=b and prior.input->>'provider'='commercial-source'
      and prior.status='FAILED' and prior.input->>'evidenceVersion'=fingerprint order by prior.created_at desc limit 1),'origin','PRICE_ADAPTIVE_SOURCE_RECOVERY');
  if not public.qa_commercial_source_allowed(p,j) then continue;end if;
  insert into public.agent_jobs(id,job_type,market,brand,created_by,input)
  values(j.id,j.job_type,j.market,j.brand,j.created_by,j.input);return;
 end loop;
 perform public.qa_commercial_previous_qa_s28_paid_plan(p);
end $function$;
