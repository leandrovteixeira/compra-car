-- QA regression; never dispatches a provider request or persists a manual job.
begin;
set local statement_timeout='20s';
set local lock_timeout='3s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$
declare p public.qa_execution_policy_revisions;c jsonb;r jsonb;j public.agent_jobs;
 u numeric;v numeric;reservation uuid;k text; outcome jsonb; quote jsonb;
 snapshot public.agent_source_snapshots; original_key text; brand_key text; priced_id text;
 window_at timestamptz; n int; original_agent_cap numeric;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 assert p.version=696 and p.mode='SUPERVISED' and not p.paused,'POLICY_CHANGED';
 assert (select count(*) from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true')=5,'FIVE_BRANDS';
 assert p.profiles#>>'{brandControls,FORD,enabled}' is distinct from 'true','FORD_OFF';
 assert p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,autoRun}'='true','PRICE_AUTORUN';
 assert p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,frequency}'='4','FOUR_WINDOWS';
 assert p.day_usd=.1 and p.month_usd=10 and p.global_slots=1,'FINANCIAL_LIMITS';
 assert p.profiles#>>'{priceBatch,status}'='CLOSED','OLD_BATCH_UNCHANGED';
 window_at:='2026-12-28 00:00-03'::timestamptz;
 for n in 1..4 loop
  window_at:=public.qa_s28e_next(window_at,4,0);
  assert window_at='2026-12-28 00:00-03'::timestamptz+make_interval(hours=>6*n),'FOUR_DAILY_WINDOWS';
 end loop;
 c:=public.qa_price_chain_candidate('1173');
 assert c->>'productId'='1173' and c->>'wire' is not null,'ORA_AUTOMATIC_CANDIDATE';
 assert c->'deterministicQuote'='null'::jsonb,'NO_DETERMINISTIC_PRICE';
 assert c->>'usd' is not null and (c->>'usd')::numeric>0 and (c->>'usd')::numeric<.01,'BOUNDED_COST';
 assert octet_length(c->>'wire')+1024<=8192,'BOUNDED_WIRE';
 assert (c->>'wire')::jsonb->>'max_output_tokens'='800','BOUNDED_OUTPUT';
 assert not ((c->>'wire')::jsonb ? 'tools'),'NO_UNBOUNDED_TOOLS';
 -- Isolate this rolled-back fixture from the real completed Worker receipt.
 select * into strict snapshot from public.agent_source_snapshots where id=
  (((c->>'wire')::jsonb->>'input')::jsonb#>>'{officialSources,0,snapshotId}')::uuid;
 update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{text}',
  to_jsonb((semantic_document->>'text')||' QA ROLLBACK FIXTURE '||gen_random_uuid()::text)) where id=snapshot.id;
 c:=public.qa_price_chain_candidate('1173');
 insert into public.qa_price_chain_state(product_id,state,reason,retry_at)
 select id,'TEST','ROLLBACK_ONLY',now()+interval '1 hour' from public.products where is_active
  and mmv_id is not null and public.qa_s28f_key(brand)='GWM'
 on conflict(product_id) do update set retry_at=excluded.retry_at;
 update public.qa_price_chain_state set retry_at=null where product_id=1173;
 -- A new readiness event does not require a priceBatch permit; Spec is independent.
 assert c->>'wire' is not null and not exists(select from public.qa_supervised_price_permits q
  join public.agent_jobs x on x.id=q.job_id where x.input->>'scope'=c->>'scope'),'NO_MANUAL_PERMIT';
 r:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','GWM',
  jsonb_build_object('productId','1173','mmvId',c->>'mmvId','model','Ora 5','version','BEV58','modelYear',2027));
 assert r->>'reason'='PRICE_AUTOMATIC_INVESTIGATION','PLANNER_AUTOMATIC_REASON';
 assert public.qa_s28i_finance(p,'GWM',(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'))='ELIGIBLE','BUDGET_ADMISSION';
 k:='qa:BR:GWM:PRICE_INTELLIGENCE';
 select cap_usd into strict original_agent_cap from public.agent_spend_budgets where budget_key=k;
 update public.agent_spend_budgets set cap_usd=.000001 where budget_key=k;
 assert public.qa_s28i_finance(p,'GWM',(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'))='AGENT_BUDGET_LIMIT','AGENT_KEY_CAP_DENIAL';
 perform public.qa_price_chain_preflight(p,'GWM');
 assert exists(select from public.qa_price_chain_state where product_id=1173 and state='BLOCKED_BUDGET'
  and reason='AGENT_BUDGET_LIMIT'),'RECORDED_AGENT_BUDGET_DENIAL';
 update public.agent_spend_budgets set cap_usd=original_agent_cap where budget_key=k;
 update public.qa_price_chain_state set retry_at=null where product_id=1173;
 p.day_usd:=0;
 assert public.qa_s28i_finance(p,'GWM',(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'))='DAY_LIMIT','BUDGET_DENIAL';
 -- Verify explicit persisted budget state with the same existing preflight.
 r:=public.qa_price_chain_preflight(p,'GWM');
 assert exists(select from public.qa_price_chain_state where state='BLOCKED_BUDGET' and reason='DAY_LIMIT'),'RECORDED_BUDGET_DENIAL';
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 k:='qa:BR:GWM:PRICE_INTELLIGENCE';
 insert into public.agent_spend_budgets(budget_key,cap_usd,reserved_usd) values(k,10,0) on conflict do nothing;
 select day_used into u from public.qa_s28_window_usage('PRICE_INTELLIGENCE');
 insert into public.agent_spend_reservations(budget_key,model,amount_usd,status)
 values(k,'PRICE_INTELLIGENCE',.099,'UNKNOWN') returning id into reservation;
 select day_used into v from public.qa_s28_window_usage('PRICE_INTELLIGENCE');
 assert v>=u+.099,'UNKNOWN_EXPOSURE_COUNTED';
 assert public.qa_s28i_finance(p,'GWM',(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'))='DAY_LIMIT','UNKNOWN_BLOCKS';
 delete from public.agent_spend_reservations where id=reservation;
 -- Five independent brand requests must all respect the same occupied slot.
 insert into public.agent_spend_reservations(budget_key,model,amount_usd,status)
 values(k,'PRICE_INTELLIGENCE',.001,'PENDING') returning id into reservation;
 for brand_key in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' loop
  assert public.qa_s28i_finance(p,brand_key,.002,false,'PRICE_INTELLIGENCE',2000)='SLOT_BUSY','FIVE_BRANDS_SINGLE_SLOT';
 end loop;
 delete from public.agent_spend_reservations where id=reservation;
 original_key:=c->>'scope';
 select * into strict snapshot from public.agent_source_snapshots where id=
  (((c->>'wire')::jsonb->>'input')::jsonb#>>'{officialSources,0,snapshotId}')::uuid;
 update public.agent_source_snapshots set observed_at=now(),content_sha256=repeat('a',64) where id=snapshot.id;
 assert public.qa_price_chain_candidate('1173')->>'scope'=original_key,'CAPTURE_METADATA_NOT_NEW_EVIDENCE';
 update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{text}',
  to_jsonb((semantic_document->>'text')||' Nova informação oficial de preço para Ora 5 BEV58.')) where id=snapshot.id;
 assert public.qa_price_chain_candidate('1173')->>'scope'<>original_key,'NEW_OFFICIAL_EVIDENCE_REOPENS';
 update public.agent_source_snapshots set semantic_document=snapshot.semantic_document,
  observed_at=snapshot.observed_at,content_sha256=snapshot.content_sha256 where id=snapshot.id;
 select pr.id::text into priced_id from public.products pr join public.vw_current_product_public_prices cp
  on cp.product_id=pr.id where pr.is_active limit 1;
 assert priced_id is not null and public.qa_price_chain_candidate(priced_id) is null,'CONFIRMED_PRICE_NOT_DUPLICATED';
 insert into public.agent_spend_reservations(budget_key,model,amount_usd,status)
 values(k,'PRICE_INTELLIGENCE',.001,'PENDING') returning id into reservation;
 assert public.qa_s28i_finance(p,'GWM',(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'))='SLOT_BUSY','GLOBAL_CONCURRENCY';
 delete from public.agent_spend_reservations where id=reservation;
 -- Simulate a completed analysis in this rolled-back transaction only.
 insert into public.agent_jobs(job_type,status,market,brand,created_by,input,completed_at)
 values('PRICE_INTELLIGENCE','COMPLETED','BR','GWM',p.actor_id,
 (c-'wire'-'panel'-'deterministicQuote')||jsonb_build_object('provider','flight-paid','revision',p.version),now()) returning * into j;
 update public.qa_price_chain_state set retry_at=null where product_id=1173;
 perform public.qa_price_chain_preflight(p,'GWM');
 assert exists(select from public.qa_price_chain_state where product_id=1173 and reason='UNCHANGED_EVIDENCE'),'REPEATED_EVIDENCE_NO_PAID_CALL';
 quote:=public.qa_price_advertised_quote('Ora 5 BEV58 Ano 2027 Preço promocional: R$ 169.900,00 válido de 01/12/2026 até 31/12/2026 Exclusivo para pessoa física',date '2026-12-28');
 assert quote->>'amount'='169900.00' and quote->>'manufacturerAdvertised'='true'
  and quote->>'commercialConditions' like '%pessoa física%','PROMOTION_CONDITIONS_PRESERVED';
 assert public.qa_price_advertised_quote('Oferta R$ 169.900,00 em 48 parcelas válido de 01/12/2026 até 31/12/2026',date '2026-12-28') is null,'INSTALLMENTS_AMBIGUOUS';
 assert public.qa_price_advertised_quote('Oferta R$ 169.900,00 válido de 01/12/2025 até 31/12/2025',date '2026-12-28') is null,'EXPIRED_OFFER';
 assert public.qa_price_advertised_quote('EV48 Oferta R$ 149.900,00 EV58 Oferta R$ 169.900,00 válido de 01/12/2026 até 31/12/2026',date '2026-12-28') is null,'AMBIGUOUS_TRIM';
 -- New exact official-price fixture takes the zero-provider route, for review only.
 update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{vehicles}',
  jsonb_build_array(jsonb_build_object('model','Ora 5','version','BEV58','modelYear',2027,
   'locator','price-heading:QA-ROLLBACK-ONLY','excerpt',
   'GWM Ora 5 BEV58 Ano 2027 Preço promocional: R$ 169.900,00 válido de 01/12/2026 até 31/12/2026 Exclusivo para pessoa física')))
 where id=snapshot.id;
 c:=public.qa_price_chain_candidate('1173');
 assert c#>>'{deterministicQuote,amount}'='169900.00','EXACT_OFFICIAL_OFFER_FOUND';
 update public.qa_price_chain_state set retry_at=null where product_id=1173;
 perform public.qa_price_chain_preflight(p,'GWM');
 assert exists(select from public.agent_findings f where f.subject->>'productId'='1173'
  and f.proposal->>'amount'='169900.00' and f.requires_review
  and f.proposal->>'commercialConditions' like '%pessoa física%'),'REVIEW_WITH_CONDITIONS';
 select count(*) into u from public.agent_findings where subject->>'productId'='1173' and finding_type='NEW_PRICE';
 update public.qa_price_chain_state set retry_at=null where product_id=1173;
 perform public.qa_price_chain_preflight(p,'GWM');
 select count(*) into v from public.agent_findings where subject->>'productId'='1173' and finding_type='NEW_PRICE';
 assert u=v,'DUPLICATE_FINDING_PREVENTED';
 assert not exists(select from public.vw_current_product_public_prices where product_id=1173),'NO_PRICE_PUBLISHED';
end $$;
select 'PASS: real QA readiness, budgets, UNKNOWN, concurrency, repeat evidence, promotional conditions; all rolled back' result;
rollback;
