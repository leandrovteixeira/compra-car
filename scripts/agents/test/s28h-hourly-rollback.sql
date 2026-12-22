-- QA integration. Policy variants are local composites, never persisted.
begin;
do $test$
declare
 p public.qa_execution_policy_revisions; cfg public.qa_execution_policy_revisions;
 pr public.products; src jsonb; r jsonb; previous jsonb; n int; ledger int; sched text; alt jsonb;
begin
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict pr from public.products where id=1234 and is_active and model_year=2027;
 src:=public.qa_s28h_panel(pr);
 if src is null then raise exception 'MISSING_KIA_SNAPSHOT';end if;
 select count(*) into n from public.agent_jobs where input->>'provider'='official-panel';
 select count(*) into ledger from public.agent_spend_reservations;
 select md5(jsonb_agg(jsonb_build_array(agent,brand,next_at,last_at) order by agent,brand)::text) into sched from public.qa_s28e_windows;
 if (select count(*) from public.product_specs where product_id in (1233,1234))<42
  or (select count(*) from public.agent_jobs where input->>'provider'='official-panel'
   and input->>'productId' in ('1233','1234') and status='COMPLETED')<4 then raise exception 'MISSING_REAL_RUNS';end if;
 if (select count(*) from public.agent_evidence where metadata->>'snapshot'=src->>'id'
   and metadata->>'priceType'='msrp')<>2 then raise exception 'MISSING_DATED_EVIDENCE';end if;
 if exists(select from public.catalog_mmv_fipe_mappings where mmv_id='9670764e-ea37-46e0-a24d-9d20da73d9f9'
   and fipe_code='018102-1' and status='CONFIRMED') then raise exception 'WRONG_VARIANT';end if;
 if not exists(select from public.qa_s28h_specs('• Sem Rodas de liga leve') where code='EX_0001' and not present)
  or not exists(select from public.qa_s28h_specs('• Rodas de liga leve • Sem Rodas de liga leve')
   where code='EX_0001' and contradictory)
  or exists(select from public.qa_s28h_specs('• Item sem informação')) then raise exception 'EVIDENCE_STATES';end if;
 if public.qa_s28h_msrp(src#>>'{v,excerpt}',date '2026-12-22')->>'amount' is distinct from '194990.00'
  or public.qa_s28h_msrp(src#>>'{v,excerpt}',date '2027-01-05') is not null
  or public.qa_s28h_msrp('Bônus R$ 20.000,00',current_date) is not null then raise exception 'PRICE_SCOPE';end if;
 cfg:=p; cfg.profiles:=jsonb_set(p.profiles,'{brandControls,KIA,enabled}','false');
 if public.qa_s28h_gap(cfg,pr,'SPEC_INTELLIGENCE',src,null)->>'state' is distinct from 'BRAND_DISABLED' then raise exception 'BRAND_OFF';end if;
 cfg:=p; cfg.profiles:=jsonb_set(p.profiles,'{agentControls,SPEC_INTELLIGENCE}','false');
 if public.qa_s28h_gap(cfg,pr,'SPEC_INTELLIGENCE',src,null)->>'state' is distinct from 'AGENT_DISABLED'
  or public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',src,null)->>'state' is distinct from 'AWAITING_REVIEW'
  then raise exception 'INDEPENDENCE';end if;
 if public.qa_s28h_gap(p,pr,'SPEC_INTELLIGENCE',src,null)->>'state' is distinct from 'AWAITING_SOURCE'
  or public.qa_s28h_gap(p,pr,'SPEC_INTELLIGENCE',null,null)->>'state' is distinct from 'AWAITING_SOURCE'
  or public.qa_s28h_gap(p,pr,'PRICE_INTELLIGENCE',null,null)->>'state' is distinct from 'AWAITING_REVIEW'
  then raise exception 'RESUME_OR_NO_SOURCE';end if;
 -- A new document on an already populated field may contradict it, never overwrite it.
 alt:=jsonb_set(src,'{v,excerpt}',to_jsonb(replace(src#>>'{v,excerpt}','aro 18"','aro 19"')));
 r:=public.qa_s28h_gap(p,pr,'SPEC_INTELLIGENCE',alt,null);
 if r->>'state' is distinct from 'CONTRADICTORY' or not (r->'conflicts' ? 'EX_0002')
    or not exists(select from public.product_specs ps join public.specs s on s.id=ps.equipment_id
        where ps.product_id=pr.id and s.code='EX_0002' and ps.value=18)
 then raise exception 'CHANGED_SOURCE_OVERWRITE';end if;
 -- The altered test excerpt is rolled back; no operator decision is created.
 n:=n+1;
 -- An interruption before commit cannot leave a claimed job.
 begin
  perform public.qa_s28h_apply(p,pr,'SPEC_INTELLIGENCE',src,'rollback-only',null);
  raise exception 'SIMULATED_RESTART';
 exception when raise_exception then
  if sqlerrm<>'SIMULATED_RESTART' then raise;end if;
 end;
 if exists(select from public.agent_jobs where input#>>'{s28Planner,evidenceVersion}'='rollback-only') then raise exception 'CLAIM_LEAK';end if;
 -- Controlled stale revision forces an atomic admission failure without touching the real policy.
 cfg:=p;cfg.version:=p.version+1;
 alt:=jsonb_set(src,'{v,excerpt}',to_jsonb((src#>>'{v,excerpt}')||' changed'));
 previous:=public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',alt,null);
 if previous->>'state' is distinct from 'BACKOFF' or public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',alt,previous) is distinct from previous
 then raise exception 'RETRY_COOLDOWN';end if;
 previous:=jsonb_set(previous,'{retryAt}',to_jsonb(now()-interval '1 minute'));
 previous:=public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',alt,previous);
 previous:=jsonb_set(previous,'{retryAt}',to_jsonb(now()-interval '1 minute'));
 previous:=public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',alt,previous);
 if previous->>'state' is distinct from 'WAIT_CHANGED_EVIDENCE' or
 public.qa_s28h_gap(cfg,pr,'PRICE_INTELLIGENCE',src,previous)->>'state' is distinct from 'AWAITING_REVIEW'
 then raise exception 'ATTEMPT_LIMIT_OR_EVIDENCE';end if;
 -- Simulate the next slot on the same snapshots and repeat after loss of in-memory state.
 update public.qa_s28e_windows set enrichment=jsonb_set(enrichment,'{hour}',to_jsonb(now()-interval '1 hour')) where enrichment is not null;
 perform public.qa_s28h_hour(p);
 perform public.qa_s28h_hour(p);
 if exists(select from jsonb_each(p.profiles->'brandControls') b where b.value->>'enabled'='true'
   and not exists(select from public.qa_s28e_windows where brand=b.key and (enrichment->>'hour')::timestamptz=date_trunc('hour',now())
     and not enrichment ? 'sqlstate')) then raise exception 'MISSED_BRAND';end if;
 if not exists(select from public.qa_s28e_windows w cross join lateral jsonb_each(w.enrichment->'products') x
  where w.brand='VOLKSWAGEN' and x.value#>>'{PRICE_INTELLIGENCE,state}'='BLOCKED_BUDGET'
   and x.value#>>'{SPEC_INTELLIGENCE,state}'='AWAITING_SOURCE') then raise exception 'BUDGET_OR_STAGE';end if;
 if (select count(*) from public.agent_jobs where input->>'provider'='official-panel')<>n
  or (select count(*) from public.agent_spend_reservations)<>ledger
  or (select md5(jsonb_agg(jsonb_build_array(agent,brand,next_at,last_at) order by agent,brand)::text) from public.qa_s28e_windows)<>sched
 then raise exception 'DUPLICATE_OR_SIDE_EFFECT';end if;
end $test$;
select 'PASS' as hourly_qa;
rollback;
