-- Run before and after deployment in Staging. No review inserts, jobs or public writes.
begin;
create temp table agent_fipe_mapping_candidates (like public.agent_fipe_mapping_candidates including all);
create temp table catalog_mmv_fipe_mappings (like public.catalog_mmv_fipe_mappings including all);
create temp table agent_dependency_nodes (like public.agent_dependency_nodes including all);
create temp table agent_dependency_edges (like public.agent_dependency_edges including all);
create temp table agent_dependency_events (like public.agent_dependency_events including all);
create temp table results(code text, outcome text, my text, spec text, price text);
do $test$
declare
 mid uuid; cid uuid; code text; fn regprocedure; def text; obj text;
 job public.agent_jobs; checkpoint text; actor uuid:=gen_random_uuid(); fp jsonb; target jsonb; before_fix boolean;
begin
 before_fix:=to_regprocedure('public.qa_s28g_niro_variant_conflict(uuid,text)') is null;
 foreach fn in array array[
   'public.agent_dependency_recalculate(text)'::regprocedure,
   'public.s26_decide_fipe_candidate(uuid,text,uuid)'::regprocedure,
   'public.qa_s28b_fipe_proposal(uuid)'::regprocedure,
   'public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure,
   'public.qa_s28b_replan_fingerprint(public.agent_jobs)'::regprocedure
 ] loop
  def:=pg_get_functiondef(fn);
  foreach obj in array array['agent_fipe_mapping_candidates','catalog_mmv_fipe_mappings',
    'agent_dependency_nodes','agent_dependency_edges','agent_dependency_events',
    'qa_s28b_replan_fingerprint','agent_dependency_recalculate','s26_decide_fipe_candidate','qa_s28b_fipe_proposal','qa_s28b_stage_proposal']
  loop
   def:=replace(def,'public.'||obj,'pg_temp.'||obj);
  end loop;
  -- The only remaining lock in the cloned RPC must not touch public rows.
  def:=replace(def,' FOR NO KEY UPDATE;',';');
  if def ~* '(insert into|update|delete from) public\.' or def not like 'CREATE OR REPLACE FUNCTION pg_temp.%'
    then raise exception 'SANDBOX_SHAPE_CHANGED'; end if;
  execute def;
 end loop;
 insert into pg_temp.agent_fipe_mapping_candidates select * from public.agent_fipe_mapping_candidates
  where mmv_id in ('14964f81-910d-4aa6-95af-1e6db5d059f7','9670764e-ea37-46e0-a24d-9d20da73d9f9');
 insert into pg_temp.catalog_mmv_fipe_mappings select * from public.catalog_mmv_fipe_mappings
  where mmv_id in ('14964f81-910d-4aa6-95af-1e6db5d059f7','9670764e-ea37-46e0-a24d-9d20da73d9f9');
 insert into pg_temp.agent_dependency_nodes select * from public.agent_dependency_nodes
  where node_key in (select 'fipe-candidate:'||id from pg_temp.agent_fipe_mapping_candidates);
 -- Recreate the initial state only in isolated copies even after a real approval.
 update pg_temp.agent_fipe_mapping_candidates set decision='PENDING',reviewed_by=null,reviewed_at=null;
 update pg_temp.catalog_mmv_fipe_mappings set status='CANDIDATE',reviewed_by=null,confirmed_at=null
  where fipe_code in ('018099-8','018100-5');
 update pg_temp.agent_dependency_nodes set state='READY';
 foreach code in array array['018102-1','018099-8','018100-5'] loop
  if before_fix and code='018102-1' then continue; end if;
  select id,mmv_id into strict cid,mid from pg_temp.agent_fipe_mapping_candidates where fipe_code=code;
  select * into strict job from public.agent_jobs where job_type='FIPE_DISCOVERY'
    and status='COMPLETED' and input->>'mmvId'=mid::text and input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
    order by completed_at desc limit 1;
  checkpoint:=pg_temp.qa_s28b_replan_fingerprint(job);
  begin
   perform pg_temp.s26_decide_fipe_candidate(cid,'ACCEPT',actor);
   if before_fix or code='018102-1' then raise exception 'UNEXPECTED_SUCCESS'; end if;
  exception when others then
   if (before_fix and sqlerrm='FIPE_MAPPING_NOT_PERSISTED') or
     (code='018102-1' and sqlerrm='FIPE_VARIANT_MISMATCH_RIO_LIMITED') then
     insert into results values(code,sqlerrm); continue;
   end if;
   raise;
  end;
  perform pg_temp.s26_decide_fipe_candidate(cid,'ACCEPT',gen_random_uuid());
  if not exists(select from pg_temp.catalog_mmv_fipe_mappings where mmv_id=mid and fipe_code=code
    and status='CONFIRMED' and reviewed_by=actor and confirmed_at is not null)
    or not exists(select from pg_temp.agent_dependency_nodes where node_key='my:mmv:'||mid and state='READY')
    or (select count(*) from pg_temp.agent_dependency_events where event_key='fipe-applied:'||cid)<>1
    then raise exception 'PERSISTENCE_FAILED'; end if;
  if checkpoint is not distinct from pg_temp.qa_s28b_replan_fingerprint(job)
    then raise exception 'PLANNER_DID_NOT_INVALIDATE'; end if;
  fp:=pg_temp.qa_s28b_fipe_proposal(mid);
  if fp->>'reviewBlocked' is distinct from 'false' then raise exception 'STILL_BLOCKED %',code; end if;
  select (fp->'target')||jsonb_build_object('productId',pr.id::text,'modelYear',pr.model_year)
    into strict target from public.products pr where pr.mmv_id=mid and pr.is_active and pr.model_year=2027;
  insert into results values(code,'CONFIRMED_IN_TEMP',
    pg_temp.qa_s28b_stage_proposal('PRODUCT_YEAR','Kia',fp->'target',null)->>'reason',
    pg_temp.qa_s28b_stage_proposal('SPEC_INTELLIGENCE','Kia',target,null)->>'reason',
    pg_temp.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','Kia',target,null)->>'reason');
 end loop;
 if exists(select from results where outcome='CONFIRMED_IN_TEMP' and
   (my is distinct from 'CANONICAL_MY_EXISTS' or spec is null or price is null
    or spec='DEPENDENCY_OR_REVIEW_BLOCKED'
    or (price='DEPENDENCY_OR_REVIEW_BLOCKED' and not exists (
      select from public.agent_findings f where f.id='38d9fe12-b9bb-45ef-a897-970ec83cb349'
        and results.code='018100-5' and f.finding_type='NEW_PRICE' and f.subject->>'productId'='1233'
        and not exists(select from public.agent_reviews r where r.finding_id=f.id))))) then raise exception 'DOWNSTREAM_BLOCKED'; end if;
end $test$;
select * from results;
rollback;
