-- Project the existing Reviews backlog; do not create cases or decisions.
set local lock_timeout='5s';
CREATE OR REPLACE FUNCTION public.qa_s28_flight_brands()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with names as (
    select upper(btrim(brand)) as key,min(btrim(brand)) as name
    from (select brand from public.catalog_mmvs where market='BR'
      union all select brand from public.brand_connector_targets
      union all select canonical_name as brand from public.brand_identities where market='BR' and status='ACTIVE') b
    where nullif(btrim(brand),'') is not null group by upper(btrim(brand))
  ) select coalesce(jsonb_agg(jsonb_build_object('key',n.key,'name',n.name,
    'lastDiscovery',(select max(updated_at) from public.brand_connector_targets t where upper(btrim(t.brand))=n.key),
    'lastExecution',(select max(coalesce(completed_at,created_at)) from public.agent_jobs j where upper(btrim(j.brand))=n.key),
    'pending',(select count(*) from public.agent_jobs j where upper(btrim(j.brand))=n.key and status in ('QUEUED','RUNNING')),
    'completed',(select count(*) from public.agent_jobs j where upper(btrim(j.brand))=n.key and status='COMPLETED'),
    'reviews',(
      select count(*) from (
        select 'finding:'||f.id::text as ref
        from public.agent_findings f join public.agent_runs r on r.id=f.run_id
        where f.requires_review and upper(btrim(r.brand))=n.key
          and not exists(select from public.agent_reviews ar where ar.finding_id=f.id)
          and (not exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text)
            or exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text and c.status='WAITING'))
        union
        select 'case:'||c.id::text
        from public.agent_review_cases c join public.agent_spec_source_validities sv on sv.source_review_case_id=c.id
        join public.catalog_mmvs m on m.id=sv.mmv_id
        where c.status='WAITING' and upper(btrim(m.brand))=n.key
      ) pending
    )
  ) order by n.key),'[]'::jsonb) from names n;
$function$;

