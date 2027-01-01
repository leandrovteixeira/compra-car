-- QA: STABLE RPCs are read-only even when invoked with HTTP POST.
do $guard$ begin if md5(pg_get_functiondef('bootsy_authority.assert_current()'::regprocedure))<>'94dadb353655583c034beeb58248a7ed' then raise exception 'M42A1_READONLY_FENCE_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION bootsy_authority.assert_current()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h jsonb; c bootsy_authority.control; a text; e text; v text;
begin
  if current_setting('transaction_read_only')='on' then
    -- PostgreSQL itself forbids any dispatch/reserve/send mutation in this transaction.
    select * into strict c from bootsy_authority.control where singleton;
  else
    -- Every writable admission holds this lock until commit, fencing concurrent CAS.
    select * into strict c from bootsy_authority.control where singleton for share;
  end if;
  h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
  if not (h ?| array['x-bootsy-protocol','x-bootsy-authority','x-bootsy-epoch']) then
    a:='V1';e:='1';v:='PLANNER_AUTHORITY_V1';
  else
    a:=h->>'x-bootsy-authority'; e:=h->>'x-bootsy-epoch';v:=h->>'x-bootsy-protocol';
  end if;
  if v is distinct from c.protocol or e is null or e !~ '^[1-9][0-9]{0,15}$'
    then raise exception 'PLANNER_AUTHORITY_TOKEN_INVALID' using errcode='55000';end if;
  if a is distinct from 'V1' then
    raise exception 'PLANNER_V2_DISPATCH_FORBIDDEN' using errcode='55000';end if;
  if a is distinct from c.authority or e::numeric is distinct from c.epoch::numeric then
    raise exception 'PLANNER_AUTHORITY_STALE' using errcode='55000';end if;
  return c.epoch;
end $function$

;
notify pgrst,'reload schema';
