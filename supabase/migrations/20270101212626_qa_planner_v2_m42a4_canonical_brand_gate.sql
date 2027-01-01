-- Canonical equality, preserving the existing brand policy, scope, evidence and lease checks.
set local lock_timeout='2s';set local statement_timeout='8s';
do $patch$ declare d text;needle text:='evidence->>''brand''=j.brand';begin
 d:=pg_get_functiondef('public.qa_s28b_can_start_fipe(uuid)'::regprocedure);
 if position(needle in d)=0 then raise exception 'M44_FIPE_BRAND_GATE_DRIFT';end if;
 execute replace(d,needle,'public.qa_s28f_key(evidence->>''brand'')=public.qa_s28f_key(j.brand)');
end $patch$;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
where signature='qa_s28b_can_start_fipe(uuid)';
notify pgrst,'reload schema';
