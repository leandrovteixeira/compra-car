-- Historical audit of the single QA correction. Rollback only. The guard rejects replay after reconciliation.
begin;
-- One-time classification of wrong variants emitted by the previous partial-token matcher.
-- The source findings remain immutable. No human review or code acceptance is generated.
do $audit$
declare x record; n int:=0;
begin
 perform 1 from public.qa_budget_policy where singleton and not enabled for update;
 if not found or not (select paused from public.qa_execution_policy_revisions order by version desc limit 1)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then raise exception 'NOT_IDLE';end if;
 for x in
  select c.id candidate,c.fipe_code,c.fipe_model_label,f.id,f.fingerprint,f.created_at,f.run_id,p.id product,m.official_version_label
  from public.agent_fipe_mapping_candidates c join public.catalog_mmvs m on m.id=c.mmv_id
  join public.products p on p.mmv_id=m.id
  join public.agent_findings f on f.subject->>'candidateId'=c.id::text and f.subject->>'mmvId'=m.id::text
  join public.agent_runs r on r.id=f.run_id
  where m.brand='Volkswagen' and m.market='BR' and r.brand='Volkswagen' and r.agent_type='FIPE_DISCOVERY'
    and c.decision='PENDING' and c.reviewed_by is null and c.reviewed_at is null and p.is_active
    and f.finding_type='FIPE_MAPPING_CANDIDATE' and f.requires_review and f.proposal->>'fipeCode'=c.fipe_code
    and f.created_at between '2026-12-14 18:14:22+00' and '2026-12-14 18:17:15+00'
    and not exists(select from public.agent_reviews a where a.finding_id=f.id)
    and not exists(select from public.agent_review_cases rc where rc.source_ref=f.id::text)
    and not exists(select from public.catalog_mmv_fipe_mappings mp where mp.mmv_id=m.id and mp.fipe_code=c.fipe_code)
    and (p.id,c.fipe_code,c.fipe_model_label) in (values
     (1075,'005554-9','Tera 1.0 170 TSI Flex 12V 5p Mec.'),
     (1075,'005556-5','Tera High 1.0 170 TSI Flex 12V 5p Aut'),
     (1075,'005557-3','Tera 1.0 MPI Flex 12V 5p Mec.'),
     (1075,'005563-8','Tera Comfort 1.0 200 TSI 12V 5p Aut'),
     (1075,'005564-6','Tera High 1.0 200 TSI 12V 5p Aut'),
     (1076,'005564-6','Tera High 1.0 200 TSI 12V 5p Aut'),
     (1082,'005528-0','TAOS Highline 1.4 250 TSI Flex Aut.'),
     (1082,'005529-8','TAOS Launching Ed. 1.4 250 TSI Flex Aut.'),
     (1083,'005527-1','TAOS Comfortline 1.4 250 TSI Flex Aut.'),
     (1083,'005529-8','TAOS Launching Ed. 1.4 250 TSI Flex Aut.'),
     (1143,'005489-5','TIGUAN Allspac R-Line 350 TSI 2.0 4x4'),
     (1221,'005524-7','Nivus Launching Ed. 1.0 200 TSI Flex Aut'),
     (1221,'005526-3','Nivus Highline 1.0 200 TSI Flex Aut.'),
     (1222,'005524-7','Nivus Launching Ed. 1.0 200 TSI Flex Aut'),
     (1222,'005525-5','Nivus Comfortline 1.0 200 TSI Flex Aut.'))
    and (c.fipe_model_label ~* 'Allspac|Launching Ed|Mec\.' or
     (m.model='Tera' and c.fipe_model_label like '%200 TSI%') or
     (m.official_version_label like 'Comfortline %' and c.fipe_model_label ilike '% Highline %') or
     (m.official_version_label like 'Highline %' and c.fipe_model_label ilike '% Comfortline %') or
     (m.official_version_label='Tera Comfort' and c.fipe_model_label like 'Tera High %'))
  for update of c,f
 loop
   update public.agent_fipe_mapping_candidates set decision='REJECT',reviewed_at=now() where id=x.candidate;
   insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
   values('s28f:variant-conflict:'||x.id,'MMV_AMBIGUOUS','AGENT_PLATFORM',x.id::text,x.fingerprint,x.created_at,'REJECTED');
   update public.agent_runs set summary=summary||jsonb_build_object('automaticReconciliations',
     coalesce(summary->'automaticReconciliations','[]')||jsonb_build_array(jsonb_build_object('findingId',x.id,
      'method','VW_LITERAL_VARIANT_CONFLICT_V1','humanDecision',false,'at',now(),'outcome','REJECT',
      'productId',x.product,'version',x.official_version_label,'candidateLabel',x.fipe_model_label))) where id=x.run_id;
   n:=n+1;
 end loop;
 if n<>15 then raise exception 'SCOPE_CHANGED %',n;end if;
end $audit$;
select b from jsonb_array_elements(qa_s28_flight_brands()) b where b->>'key'='VOLKSWAGEN';
rollback;
