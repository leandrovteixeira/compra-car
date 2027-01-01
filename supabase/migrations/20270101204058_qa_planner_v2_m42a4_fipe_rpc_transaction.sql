-- Shared token contract for the separately approved future operational gate.
-- This migration DOES NOT replace assert_operational or open the closed QA guard.
set local lock_timeout='2s';set local statement_timeout='8s';
create function bootsy_planner_v2.validated_operational_epoch() returns bigint
language plpgsql security definer set search_path='' as $f$
declare c bootsy_authority.control;h jsonb;
begin
 if current_setting('transaction_read_only')='on' then
  -- PostgreSQL forbids job/reserve/send/domain writes in this transaction.
  select * into strict c from bootsy_authority.control where singleton;
 else
  -- Every writable admission/execution still fences concurrent administrative CAS.
  select * into strict c from bootsy_authority.control where singleton for share;
 end if;
 h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 if c.authority<>'V2' or h->>'x-bootsy-protocol' is distinct from c.protocol
  or h->>'x-bootsy-authority' is distinct from c.authority
  or h->>'x-bootsy-epoch' is distinct from c.epoch::text
 then raise exception 'V2_STALE_PRODUCER' using errcode='55000';end if;
 return c.epoch;
end $f$;
revoke all on function bootsy_planner_v2.validated_operational_epoch() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
