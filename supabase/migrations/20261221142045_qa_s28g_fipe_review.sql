-- QA only. Preserve the existing review action, trigger and planner checkpoints.
create or replace function public.qa_s28g_niro_variant_conflict(mid uuid, code text)
returns boolean language sql stable security invoker set search_path='' as $$
 select code='018102-1' and exists (
   select from public.catalog_mmvs where id=mid and market='BR'
     and upper(btrim(brand))='KIA' and upper(btrim(model))='NIRO'
     and upper(btrim(official_version_label))='SX PRESTIGE'
 )
$$;
revoke all on function public.qa_s28g_niro_variant_conflict(uuid,text) from public,anon,authenticated;
grant execute on function public.qa_s28g_niro_variant_conflict(uuid,text) to service_role;

CREATE OR REPLACE FUNCTION public.s26_decide_fipe_candidate(p_candidate uuid, p_decision text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE c public.agent_fipe_mapping_candidates; n public.agent_dependency_nodes;
BEGIN
 IF p_actor IS NULL OR p_decision IS NULL OR p_decision NOT IN ('ACCEPT','REJECT','DEFER') THEN RAISE EXCEPTION 'INVALID_FIPE_DECISION'; END IF;
 SELECT * INTO c FROM public.agent_fipe_mapping_candidates WHERE id=p_candidate FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'FIPE_CANDIDATE_MISSING'; END IF;
 IF p_decision='ACCEPT' THEN
  -- Serialize competing codes for one MMV, even when there is no mapping yet.
  PERFORM 1 FROM public.catalog_mmvs WHERE id=c.mmv_id FOR NO KEY UPDATE;
  IF public.qa_s28g_niro_variant_conflict(c.mmv_id,c.fipe_code)
  THEN RAISE EXCEPTION 'FIPE_VARIANT_MISMATCH_RIO_LIMITED'; END IF;
 END IF;
 SELECT * INTO n FROM public.agent_dependency_nodes WHERE node_key='fipe-candidate:'||c.id FOR UPDATE;
 IF p_decision='ACCEPT' AND (n.state IS DISTINCT FROM 'READY' AND n.state IS DISTINCT FROM 'APPLIED')
 THEN RAISE EXCEPTION 'FIPE_DEPENDENCY_NOT_READY'; END IF;
 IF c.decision='ACCEPT' AND p_decision<>'ACCEPT' THEN RAISE EXCEPTION 'FIPE_ALREADY_APPLIED'; END IF;
 IF c.decision IS DISTINCT FROM p_decision THEN
  UPDATE public.agent_fipe_mapping_candidates SET decision=p_decision,reviewed_by=p_actor,reviewed_at=now() WHERE id=c.id;
 END IF;
 IF p_decision='ACCEPT' THEN
  IF EXISTS(SELECT 1 FROM public.catalog_mmv_fipe_mappings m WHERE m.mmv_id=c.mmv_id AND m.status='CONFIRMED' AND m.fipe_code<>c.fipe_code)
  THEN RAISE EXCEPTION 'FIPE_EXISTING_CANONICAL_CONFLICT'; END IF;
  INSERT INTO public.catalog_mmv_fipe_mappings
   (mmv_id,fipe_code,fipe_model_label,source_kind,source_url,confidence,status,reviewed_by,confirmed_at)
  VALUES(c.mmv_id,c.fipe_code,c.fipe_model_label,'SECONDARY',c.source_url,c.match_confidence,'CONFIRMED',p_actor,now())
  ON CONFLICT (mmv_id,fipe_code) DO UPDATE
    SET status='CONFIRMED', reviewed_by=excluded.reviewed_by, confirmed_at=excluded.confirmed_at
    WHERE catalog_mmv_fipe_mappings.status='CANDIDATE';
  IF NOT EXISTS(SELECT 1 FROM public.catalog_mmv_fipe_mappings m WHERE m.mmv_id=c.mmv_id AND m.fipe_code=c.fipe_code AND m.status='CONFIRMED')
  THEN RAISE EXCEPTION 'FIPE_MAPPING_NOT_PERSISTED'; END IF;
  UPDATE public.agent_dependency_nodes SET state='APPLIED',revision=revision+1,updated_at=now()
  WHERE node_key='fipe-candidate:'||c.id AND state<>'APPLIED';
  INSERT INTO public.agent_dependency_nodes(node_key,entity_kind,entity_ref,state)
   VALUES('my:mmv:'||c.mmv_id,'MODEL_YEAR',c.mmv_id::text,'BLOCKED')
   ON CONFLICT(node_key) DO NOTHING;
  INSERT INTO public.agent_dependency_edges(predecessor_key,successor_key)
   VALUES('fipe-candidate:'||c.id,'my:mmv:'||c.mmv_id)
   ON CONFLICT DO NOTHING;
  PERFORM public.agent_dependency_recalculate('my:mmv:'||c.mmv_id);
  INSERT INTO public.agent_dependency_events(event_key,node_key,event_type,payload)
   VALUES('my-ready:fipe:'||c.id,'my:mmv:'||c.mmv_id,'DEPENDENCY_READY',
     jsonb_build_object('mmvId',c.mmv_id,'fipeCode',c.fipe_code,'source','FIPE_APPROVAL'))
   ON CONFLICT(event_key) DO NOTHING;
  INSERT INTO public.agent_dependency_events(event_key,node_key,event_type,payload)
   VALUES('fipe-applied:'||c.id,'fipe-candidate:'||c.id,'CANONICAL_APPLIED',
     jsonb_build_object('mmvId',c.mmv_id,'fipeCode',c.fipe_code))
   ON CONFLICT(event_key) DO NOTHING;
 ELSE
  UPDATE public.agent_dependency_nodes SET state='BLOCKED',revision=revision+1,updated_at=now()
  WHERE node_key='fipe-candidate:'||c.id AND state<>'BLOCKED';
 END IF;
 RETURN jsonb_build_object('decision',p_decision,'mmvId',c.mmv_id,'fipeCode',c.fipe_code);
END $function$;

revoke all on function public.s26_decide_fipe_candidate(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.s26_decide_fipe_candidate(uuid,text,uuid) to service_role;

-- Ignore only the distinct edition after Prestige has its own confirmed mapping.
-- Keep the alternative visible and leave all review records untouched.
do $patch$
declare
 def text;
 anchor text;
 predicate text;
 item record;
begin
 for item in select * from (values
   ('public.qa_s28b_fipe_proposal(uuid)'::regprocedure,'f','m.id'),
   ('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure,'uf','mmv')
 ) as targets(fn,alias_name,mid)
 loop
  def:=pg_get_functiondef(item.fn);
  anchor:='where '||item.alias_name||'.requires_review and ';
  if position('qa_s28g_niro_variant_conflict' in def)>0 then continue; end if;
  if array_length(string_to_array(def,anchor),1)<>2 then
    raise exception 'S28G_REVIEW_FILTER_CHANGED %',item.fn;
  end if;
  predicate:=format($filter$not (
      %1$s.finding_type='FIPE_MAPPING_CANDIDATE'
      and exists (
        select from public.agent_fipe_mapping_candidates alt
        join public.catalog_mmv_fipe_mappings mp on mp.mmv_id=alt.mmv_id
        where alt.id::text=%1$s.subject->>'candidateId' and alt.mmv_id=%2$s
          and alt.fipe_code=%1$s.proposal->>'fipeCode'
          and public.qa_s28g_niro_variant_conflict(alt.mmv_id,alt.fipe_code)
          and mp.fipe_code='018100-5' and mp.status='CONFIRMED'
      )
    ) and $filter$,item.alias_name,item.mid);
  execute replace(def,anchor,anchor||predicate);
 end loop;
end $patch$;
notify pgrst, 'reload schema';
