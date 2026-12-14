-- Compra Car QA only. Requires the paused Ford baseline and an active administrator.
-- Run as one transaction. Revisions roll back but sequence numbers may advance.
begin;
with cases as (
select f,h,t,public.qa_s28e_next(t,f,h) n
from unnest(array[1,2,3,4,6,8,12,24]) f cross join generate_series(0,23) h
cross join generate_series('2026-12-31 00:00-03'::timestamptz,'2026-12-31 23:30-03','30 minutes') t)
select f,count(*) cases,count(*) filter(where n is null or n<=t or n>t+make_interval(hours=>24/f)
 or mod(extract(hour from n at time zone 'America/Sao_Paulo')::int+24-h,24/f)<>0
 or extract(minute from n)<>0) errors,count(*) filter(where n>='2027-01-01 00:00-03') rollover,
 public.qa_s28e_next(now(),0,0) is null and public.qa_s28e_next(now(),5,0) is null manual_invalid
 from cases group by f order by f;

do $test$
declare p public.qa_execution_policy_revisions; v bigint; a uuid; ag text; f int;
 agents text[]:=array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'];
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 v:=p.version;a:=p.actor_id;
 if not p.paused or p.global_slots<>1 or (select enabled from public.qa_budget_policy where singleton) then raise exception 'UNSAFE';end if;
 v:=public.qa_s28_toggle_flight_control(v,a,'brand','FORD',false);
 foreach ag in array agents loop
  v:=public.qa_s28_toggle_flight_control(v,a,'agent',ag,true);
  foreach f in array array[0,1,2,3,4,6,8,12,24] loop
   v:=public.qa_s28e_schedule(v,a,ag,f,23,true);
   if public.qa_s28e_schedule(v,a,ag,f,23,true)<>v or not exists(select from public.qa_execution_policy_revisions where version=v and profiles#>array['agentSchedules',ag]=jsonb_build_object('frequency',f,'hour',23,'autoRun',true)) then raise exception 'PERSISTENCE'; end if;
  end loop;
 end loop;
 v:=public.qa_s28_edit_brand_control(v,a,'VOLKSWAGEN',true,'SUPERVISED',agents);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28E Volkswagen QA validation rollback','{"mode":"SUPERVISED","paused":false}');
 select * into strict p from public.qa_execution_policy_revisions where version=v;
 if (select count(*) from public.qa_s28e_windows where next_at is not null)<>6 then raise exception 'UNEXPECTED_WINDOWS';end if;
 foreach ag in array agents loop
  if not exists(select from public.qa_s28e_windows w where w.agent=ag and w.brand='VOLKSWAGEN' and next_at=public.qa_s28e_next(now(),24,23)) then raise exception 'MISSING_WINDOW %',ag;end if;
 end loop;
 update public.qa_s28e_windows set next_at=date_trunc('hour',now()) where brand='VOLKSWAGEN';
 perform public.qa_s28e_tick(p);
 if (select count(*) from public.qa_s28e_windows where scanned_at=now() and brand='VOLKSWAGEN' and last_at=date_trunc('hour',now()))<>6 then raise exception 'FIRST_TICK'; end if;
 create temporary table captured on commit drop as select * from public.qa_s28e_windows;
 perform public.qa_s28e_tick(p);
 if exists(select * from public.qa_s28e_windows except select * from captured) or exists(select * from captured except select * from public.qa_s28e_windows) then raise exception 'DUPLICATE_TICK';end if;
end $test$;
select count(*) scanned,count(distinct last_at) slots,min(next_at-last_at) step from public.qa_s28e_windows where scanned_at=now();
rollback;

-- Read-only brand baseline.
with names as (select unnest(array['VOLKSWAGEN','VW']) k), active as (select id,upper(trim(brand)) k from products where is_active), pending as (select upper(trim(r.brand)) k,count(*) findings from agent_findings f join agent_runs r on r.id=f.run_id where f.requires_review and not exists(select from agent_reviews ar where ar.finding_id=f.id) and (not exists(select from agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text) or exists(select from agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text and c.status='WAITING')) group by 1)
select k,(select count(*) from catalog_mmvs where market='BR' and upper(trim(brand))=n.k and status='ACTIVE') mmvs,(select count(*) from active a where a.k=n.k) products,(select count(*) from product_specs s join active a on a.id=s.product_id where a.k=n.k) specs,(select count(distinct product_id) from product_specs s join active a on a.id=s.product_id where a.k=n.k) with_specs,(select count(distinct product_id) from vw_current_product_public_prices s join active a on a.id=s.product_id where a.k=n.k) prices,findings from names n left join pending using(k);
