-- QA ONLY: failed imports remain immutable/auditable; reuse requires exact item digest.
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table bootsy_planner_v2.ledger_frames add column blocked_reason text;
create function bootsy_planner_v2.m3_import_guard() returns trigger language plpgsql set search_path='' as $f$
begin
 if TG_TABLE_NAME='ledger_frames' then
  if old.blocked_reason is not null then raise exception 'M3_FRAME_QUARANTINED';end if;
 elsif exists(select from bootsy_planner_v2.ledger_frames where id=new.frame_id and blocked_reason is not null)
 then raise exception 'M3_FRAME_QUARANTINED';end if;
 return new;
end $f$;
create trigger m3_immutable_failed_import before update on bootsy_planner_v2.ledger_frames for each row execute function bootsy_planner_v2.m3_import_guard();
create trigger m3_no_stage_failed_import before insert on bootsy_planner_v2.ledger_stage for each row execute function bootsy_planner_v2.m3_import_guard();
create function public.qa_planner_v2_m3_quarantine(p_id uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $f$
begin
 if length(p_reason) not between 1 and 500 then raise exception 'M3_FAILURE_REASON_REQUIRED';end if;
 update bootsy_planner_v2.ledger_frames set blocked_reason=p_reason
 where id=p_id and status='STAGING' and processed=0 and blocked_reason is null;
 if not found then raise exception 'M3_UNSTARTED_FRAME_REQUIRED';end if;
end $f$;
create function public.qa_planner_v2_m3_reuse(p_from uuid,p_to uuid,p_refs jsonb) returns jsonb language plpgsql security definer set search_path='' as $f$
declare items jsonb;n integer;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if jsonb_typeof(p_refs) is distinct from 'array' or jsonb_array_length(p_refs) not between 1 and 100 then raise exception 'M3_REUSE_BOUND_REQUIRED';end if;
 select jsonb_agg(s.payload order by s.item_key collate "C"),count(*) into items,n
 from bootsy_planner_v2.ledger_stage s
 where s.frame_id=p_from and exists(select from jsonb_array_elements(p_refs) r where r->>'key'=s.item_key and r->>'digest'=s.payload_digest);
 if n=0 then return jsonb_build_object('reused',0);end if;
 perform public.qa_planner_v2_m3_stage(p_to,items);
 return jsonb_build_object('reused',n);
end $f$;
revoke all on function bootsy_planner_v2.m3_import_guard() from public,anon,authenticated,service_role;
revoke all on function public.qa_planner_v2_m3_quarantine(uuid,text) from public,anon,authenticated;
revoke all on function public.qa_planner_v2_m3_reuse(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_quarantine(uuid,text) to service_role;
grant execute on function public.qa_planner_v2_m3_reuse(uuid,uuid,jsonb) to service_role;

