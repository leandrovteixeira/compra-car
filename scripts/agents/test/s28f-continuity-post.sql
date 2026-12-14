-- Staging only. Validate idempotency from the restored policy.
begin;
do $test$
declare p public.qa_execution_policy_revisions; v bigint; a uuid; ag text; f int;
 agents text[]:=array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'];
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 v:=p.version;a:=p.actor_id;
 if v<>599 or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) or not p.paused or p.global_slots<>1 or (select enabled from public.qa_budget_policy where singleton) then raise exception 'UNSAFE';end if;
 v:=public.qa_s28_toggle_flight_control(v,a,'brand','FORD',false);
 foreach ag in array agents loop
  v:=public.qa_s28_toggle_flight_control(v,a,'agent',ag,true);
  v:=public.qa_s28e_schedule(v,a,ag,0,0,true);
 end loop;
 v:=public.qa_s28_edit_brand_control(v,a,'VW',true,'SUPERVISED',agents);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28F Volkswagen QA official FIPE and downstream reuse','{"mode":"SUPERVISED","paused":false}');
 select * into strict p from public.qa_execution_policy_revisions where version=v;
 if (select array_agg(key) from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true') is distinct from array['VOLKSWAGEN']
 or (select count(*) from jsonb_each_text(p.profiles->'agentControls') where value='true')<>6
 or exists(select from unnest(agents) k where public.qa_s28_brand_policy_reason(p,'VW',k,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or p.profiles#>>array['agentSchedules',k,'autoRun'] is distinct from 'true') then raise exception 'SCOPE_MISMATCH';end if;
end $test$;
do $check$
begin
 if exists(select from public.claim_next_agent_job()) or exists(select from public.claim_next_agent_job())
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
 then raise exception 'DUPLICATE_VW_DISPATCH';end if;
end $check$;
select count(*) as active from public.agent_jobs where status in ('QUEUED','RUNNING');
rollback;

select p.id,m.id mmv,m.model,m.official_version_label label,p.production_year py,p.model_year my,y.id year_id,y.status my_status,c.fipe_code,c.decision,mp.status mapping,mp.source_kind,mp.model_year_hint,mn.state my_node,fn.state fipe_node,rc.status review_case,
 (qa_s28b_fipe_proposal(m.id))->>'reviewBlocked' blocked,
 (select count(*) from agent_reviews where finding_id=f.id) human_reviews,
 (select count(*) from agent_fipe_model_year_candidates a where a.mmv_id=m.id and a.decision='PENDING') open_years,
 (select count(*) from catalog_mmv_model_years z where z.mmv_id=m.id) year_count,
 (select count(*) from product_specs s where s.product_id=p.id) specs, vp.amount msrp
 from products p join catalog_mmvs m on m.id=p.mmv_id
 left join catalog_mmv_fipe_mappings mp on mp.mmv_id=m.id
 left join agent_fipe_mapping_candidates c on c.mmv_id=m.id and c.decision<>'REJECT'
 left join agent_findings f on f.subject->>'candidateId'=c.id::text
 left join agent_review_cases rc on rc.source_ref=f.id::text and rc.source_kind='AGENT_PLATFORM'
 left join agent_dependency_nodes fn on fn.node_key='fipe-candidate:'||c.id
 left join agent_dependency_nodes mn on mn.node_key='my:mmv:'||m.id
 left join catalog_mmv_model_years y on y.mmv_id=m.id and y.model_year=p.model_year and y.production_year=p.production_year
 left join vw_current_product_public_prices vp on vp.product_id=p.id
 where p.is_active and p.brand='VW' order by 1;
