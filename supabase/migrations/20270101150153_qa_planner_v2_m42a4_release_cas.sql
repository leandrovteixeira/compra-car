-- Prepared administrative contract. No grants to services, no authority/epoch update here.
-- The QA control constraint and closed operational guard remain unchanged.
set local lock_timeout='2s';
set local statement_timeout='8s';
create function bootsy_authority.cas(p_authority text,p_epoch bigint,p_revision bigint,p_next text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare c bootsy_authority.control; old_epoch bigint;
begin
 if length(btrim(coalesce(p_reason,''))) not between 8 and 500 then raise exception 'PLANNER_AUTHORITY_REASON_REQUIRED';end if;
 select * into strict c from bootsy_authority.control where singleton for update;
 if c.authority is distinct from p_authority or c.epoch is distinct from p_epoch or c.revision is distinct from p_revision
 then raise exception 'PLANNER_AUTHORITY_CAS_CONFLICT' using errcode='40001';end if;
 if not ((c.authority in('V1','V2') and p_next='DRAINING') or (c.authority='DRAINING' and p_next in('V1','V2')))
 then raise exception 'PLANNER_AUTHORITY_TRANSITION_INVALID';end if;
 if c.epoch>=9007199254740991 or c.revision>=9007199254740991 then raise exception 'PLANNER_AUTHORITY_EPOCH_EXHAUSTED';end if;
 if c.authority='DRAINING' and (
  exists(select from public.agent_jobs where status='RUNNING')
  or exists(select from public.watcher_schedule_jobs where status='RUNNING')
  or exists(select from bootsy_planner_v2.job_leases where state='RUNNING')
  or exists(select from public.agent_spend_reservations where status='PENDING')
  or exists(select from public.qa_execution_authorizations a where a.reservation_id is null or
   not exists(select from public.agent_spend_reservations r where r.id=a.reservation_id and r.status in('COMPLETED','RELEASED','UNKNOWN'))))
 then raise exception 'PLANNER_AUTHORITY_DRAIN_INCOMPLETE';end if;
 old_epoch:=c.epoch;
 update bootsy_authority.control set authority=p_next,epoch=epoch+1,revision=revision+1,changed_at=clock_timestamp()
 where singleton returning * into c;
 insert into bootsy_authority.transitions(revision,previous_epoch,epoch,authority,reason,actor)
 values(c.revision,old_epoch,c.epoch,c.authority,p_reason,session_user);
 return jsonb_build_object('protocol',c.protocol,'authority',c.authority,'epoch',c.epoch,'revision',c.revision);
end $f$;
revoke all on function bootsy_authority.cas(text,bigint,bigint,text,text) from public,anon,authenticated,service_role;
