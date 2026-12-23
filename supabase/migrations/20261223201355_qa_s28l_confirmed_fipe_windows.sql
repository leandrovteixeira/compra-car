do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_fipe_proposal(uuid)'::regprocedure);
begin
 if strpos(src,$old$select case when slot is null then proposal else proposal||jsonb_build_object($old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$select case when slot is null then proposal else proposal||jsonb_build_object($old$,$new$select case when watch.slot is not null then proposal||jsonb_build_object(
   'eligibility','ELIGIBLE','fipeWindow',watch.slot,'monitorConfirmed',true,
   'baseEvidenceVersion',proposal->>'evidenceVersion',
   'evidenceVersion',md5(jsonb_build_array('FIPE_MONITOR',proposal->>'evidenceVersion',extract(epoch from watch.slot))::text))
   when checkpoint.slot is null then proposal else proposal||jsonb_build_object($new$);
 if strpos(src,$old$'baseEvidenceVersion',proposal->>'evidenceVersion','fipeWindow',slot,
    'evidenceVersion',md5((proposal->>'evidenceVersion')||':'||extract(epoch from slot)::text))
    $old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$'baseEvidenceVersion',proposal->>'evidenceVersion','fipeWindow',slot,
    'evidenceVersion',md5((proposal->>'evidenceVersion')||':'||extract(epoch from slot)::text))
    $old$,$new$'baseEvidenceVersion',proposal->>'evidenceVersion','fipeWindow',checkpoint.slot,
    'evidenceVersion',md5((proposal->>'evidenceVersion')||':'||extract(epoch from checkpoint.slot)::text))
    $new$);
 if strpos(src,$old$limit 1) checkpoint on true;$old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$limit 1) checkpoint on true;$old$,$new$limit 1) checkpoint on true
  left join lateral (
   select w.last_at slot from public.qa_s28e_windows w
   where w.brand=public.qa_s28f_key(proposal->>'brand') and w.agent='FIPE_DISCOVERY'
    and w.scanned_at is not null and w.last_at<=now()
    and proposal->>'reviewBlocked'='false' and proposal->>'eligibility'='HAS_CANONICAL_MY'
    and public.qa_s28l_fipe_monitor(p_mmv) is not null
   order by w.last_at desc limit 1) watch on true;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
begin
 if strpos(src,$old$or public.qa_s28g_has_new_year(cm.id))$old$)=0 then raise exception 'DRIFT claim_next_agent_job()';end if;
 src:=replace(src,$old$or public.qa_s28g_has_new_year(cm.id))$old$,$new$or public.qa_s28g_has_new_year(cm.id)
         or fp.receipt->>'monitorConfirmed'='true')$new$);
 execute src;
end $patch$;
