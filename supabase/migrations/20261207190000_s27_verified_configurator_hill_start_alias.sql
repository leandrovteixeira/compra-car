-- QA: permit learning only for a literal, corroborated configurator equivalence.
create or replace function public.s27_configurator_alias_can_learn(p_finding uuid,p_spec bigint)
returns boolean language sql stable security definer set search_path to '' as $gate$
 select exists (
   select 1 from public.agent_findings f
   join public.agent_runs r on r.id=f.run_id
   join public.specs s on s.id=p_spec and s.is_active
   where f.id=p_finding
     and public.s27_operator_spec_source(f,r)->>'kind'='OFFICIAL_HTML'
     and s.code='SF_0023' and s.type='binary' and s.unit is null
     and lower(btrim(s.display_pt))='assistente de partida em rampa (hac)'
     and f.proposal->>'kind'='binary' and f.proposal->>'inputUnit' is null
     and f.proposal->'candidateCodes'=jsonb_build_array(s.code)
     and f.proposal->>'rawValue'='STANDARD'
     and lower(btrim(f.proposal->>'sourceLabel'))='assistente de partida em rampa'
     and lower(btrim(f.payload->>'sourceExcerpt'))='assistente de partida em rampas (hill start assist)'
     and f.payload->>'aliasProposal'=f.payload->>'sourceExcerpt'
     and not exists (
       select 1 from public.agent_evidence e where e.finding_id=f.id
         and coalesce(e.excerpt,'') ~* '(VALIDAR|TBD)'
     )
     and not exists (
       select 1 from public.spec_field_aliases a
       where a.status='CONFIRMED' and a.value_type=s.type
         and a.alias_key=regexp_replace(lower(btrim(f.proposal->>'sourceLabel')),'[[:space:]]+',' ','g')
         and a.target_spec_id<>s.id
     )
 );
$gate$;
revoke all on function public.s27_configurator_alias_can_learn(uuid,bigint) from public,anon,authenticated;
grant execute on function public.s27_configurator_alias_can_learn(uuid,bigint) to service_role;

CREATE OR REPLACE FUNCTION public.s27_operator_spec_decision(p_finding uuid, p_fingerprint text, p_target_spec bigint, p_action text, p_numeric_value numeric, p_is_present boolean, p_measurement_method text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 f public.agent_findings;r public.agent_runs;s public.specs;
 v_alias text;v_key text;v_unit text;v_hash text;
 v_case public.agent_review_cases;v_evt uuid;v_alias_target bigint;v_conflict bigint;
 v_result jsonb;v_exists boolean;v_origin jsonb;
begin
 if p_action is null or p_action not in ('LINK','LEARN','BOTH','REJECT') or p_finding is null
 or length(coalesce(p_fingerprint,''))<16 or p_actor is null
 then raise exception 'OPERATOR_SPEC_COMMAND_INVALID';end if;
 if not exists(select 1 from public.profiles where id=p_actor and status='active'
  and lower(role::text) in ('admin','master'))
 then raise exception 'OPERATOR_NOT_AUTHORIZED';end if;
 select * into f from public.agent_findings where id=p_finding for update;
 if not found or f.fingerprint is distinct from p_fingerprint
 or f.finding_type<>'UNMATCHED_SPEC'
 or f.proposal->>'reviewOnly' is distinct from 'true'
 then raise exception 'OPERATOR_SPEC_FINDING_INELIGIBLE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 v_origin:=public.s27_operator_spec_source(f,r);
 if v_origin is null then raise exception 'OPERATOR_SPEC_RUN_INELIGIBLE';end if;

 if p_action='REJECT' then
   if exists(select 1 from public.agent_reviews where finding_id=f.id and decision='ACCEPT')
    or exists(select 1 from public.agent_operator_spec_value_bindings where finding_id=f.id)
   then raise exception 'OPERATOR_SPEC_ALREADY_APPROVED';end if;
   select exists(select 1 from public.agent_reviews where finding_id=f.id and decision='REJECT')
    into v_exists;
   if v_exists then return jsonb_build_object('status','ALREADY_REJECTED');end if;
   insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
    values(f.id,'REJECT','Rejeitado pelo operador sem modificação canônica',p_actor);
   return jsonb_build_object('status','REJECTED');
 end if;
 if p_target_spec is null then raise exception 'OPERATOR_SPEC_TARGET_REQUIRED';end if;
 select * into s from public.specs where id=p_target_spec and is_active=true for share;
 if not found or (s.type not in ('binary','numeric') and not
   (v_origin->>'kind'='OFFICIAL_HTML' and p_action='LINK' and s.type='scale')) then
  raise exception 'OPERATOR_SPEC_TARGET_INVALID';end if;
 if exists(select 1 from public.agent_reviews where finding_id=f.id and decision='REJECT')
 then raise exception 'OPERATOR_SPEC_ALREADY_REJECTED';end if;
 if p_action in ('LEARN','BOTH') then
   if s.type is distinct from f.proposal->>'kind' then raise exception 'OPERATOR_GLOBAL_ALIAS_TYPE_MISMATCH';end if;
   v_unit:=nullif(btrim(f.proposal->>'inputUnit'),'');
   if s.type='numeric' and (v_unit is null or
     lower(v_unit) is distinct from lower(coalesce(s.unit,''))) then
     raise exception 'OPERATOR_GLOBAL_ALIAS_UNIT_MISMATCH';end if;
   if s.type='binary' and v_unit is not null then
     raise exception 'OPERATOR_GLOBAL_ALIAS_UNIT_MISMATCH';end if;
   v_alias:=nullif(btrim(f.proposal->>'sourceLabel'),'');
   if v_origin->>'kind'='OFFICIAL_HTML' then
    if not public.s27_configurator_alias_can_learn(f.id,s.id)
    then raise exception 'OPERATOR_GLOBAL_ALIAS_EVIDENCE_INVALID';end if;
    v_hash:=v_origin->>'sha';
   else
    v_hash:=f.payload->>'sourceDocumentSha256';
    if coalesce(length(v_alias),0)<5 or length(v_alias)>200 or
     v_hash !~ '^[a-f0-9]{64}$'
     or not exists(select 1 from public.agent_evidence e where e.finding_id=f.id
       and e.metadata->>'sourceSha256'=v_hash and length(coalesce(e.excerpt,''))>0)
    then raise exception 'OPERATOR_GLOBAL_ALIAS_EVIDENCE_INVALID';end if;
   end if;
   if exists(select 1 from public.agent_evidence e where e.finding_id=f.id and
     (e.excerpt ~* 'VALIDAR' or e.excerpt ~* 'TBD'))
     or (v_hash='c680751f5cbed9e7773fc9170fe2fcf22486b96014ab4b55af83e418dd2ee138'
       and lower(v_alias) like '%pneus traseiros%')
   then raise exception 'OPERATOR_GLOBAL_ALIAS_UNVERIFIED_SOURCE';end if;
   -- Global learning needs an unambiguous conceptual phrase; never teach
   -- one vehicle's range interpretation or a generic label across all marques.
   v_key:=regexp_replace(lower(btrim(v_alias)),'[[:space:]]+',' ','g');
   if v_key ~* '(autonomia|eletrica combinada|elétrica combinada|wltp|inmetro)'
    or v_key in ('potência','potencia','torque','bateria','largura',
      'altura','comprimento','peso','autonomia','consumo','motor')
   then raise exception 'OPERATOR_GLOBAL_ALIAS_AMBIGUOUS';end if;
   perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('GLOBAL_SPEC_ALIAS:'||v_key||':'||s.type,14));
   select a.target_spec_id into v_conflict from public.spec_field_aliases a
    where a.alias_key=v_key and a.value_type=s.type and a.status='CONFIRMED'
    and a.target_spec_id<>s.id limit 1;
   if found then raise exception 'OPERATOR_GLOBAL_ALIAS_CONFLICT';end if;
 end if;
 -- Both operations occur in the same Postgres transaction. If learning
 -- fails, a preceding value link is rolled back atomically.
 if p_action in ('LINK','BOTH') then
   v_result:=public.s27_operator_bind_document_value(
    p_finding,p_fingerprint,p_target_spec,p_numeric_value,p_is_present,
    p_measurement_method,true,p_actor);
 end if;
 if p_action in ('LEARN','BOTH') then
   select a.target_spec_id into v_alias_target from public.spec_field_aliases a
    where a.alias_key=v_key and a.value_type=s.type and a.source_context_key='GLOBAL'
      and a.status='CONFIRMED' limit 1;
   if found and v_alias_target<>s.id then raise exception 'OPERATOR_GLOBAL_ALIAS_CONFLICT';end if;
   insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
    source_snapshot_fingerprint,source_observed_at,status)
    values('s27:operator-global-alias:'||f.id::text,'SPEC_AMBIGUOUS','AGENT_PLATFORM',
      f.id::text,f.fingerprint,f.created_at,'WAITING')
    on conflict(scope_key) do nothing;
   select * into v_case from public.agent_review_cases
    where scope_key='s27:operator-global-alias:'||f.id::text for update;
   if v_case.source_snapshot_fingerprint<>f.fingerprint then
     raise exception 'OPERATOR_GLOBAL_ALIAS_STALE';end if;
   if v_case.status<>'APPROVED' then
     if v_case.status<>'WAITING' then raise exception 'OPERATOR_GLOBAL_ALIAS_CASE_NOT_WAITING';end if;
     insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,
      action,resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,
      effect_receipt,note)
     values(v_case.id,v_case.revision,f.fingerprint,'MERGE','APPROVED',p_actor,
       's27:operator-global-alias:'||f.id::text,'SPEC_FIELD',s.id::text,
       jsonb_build_object('scope','GLOBAL','specId',s.id,'label',v_alias,
         'sourceFindingId',f.id,'noVehicleValueWritten',p_action='LEARN'),
       'Alias semântico global confirmado pelo operador')
     returning id into v_evt;
     if v_alias_target is null then
       insert into public.spec_field_aliases(locale,category_key,source_context_key,
        value_type,alias,alias_key,target_spec_id,decision_event_id,source_reference,status)
       values('pt-BR',coalesce(nullif(s.spec_set,''),'GENERAL'),'GLOBAL',
        s.type,v_alias,v_key,s.id,v_evt,f.payload->>'sourceUrl','CONFIRMED');
     end if;
     update public.agent_review_cases set status='APPROVED',revision=revision+1,
       updated_at=now() where id=v_case.id;
     if p_action='LEARN' then
       insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
       values(f.id,'ACCEPT','Alias GLOBAL criado sem vincular valor ao veículo',p_actor);
     end if;
   end if;
 end if;
 return jsonb_build_object('status','APPROVED','action',p_action,
  'specCode',s.code,'linked',p_action in ('LINK','BOTH'),
  'globalAlias',p_action in ('LEARN','BOTH'),
  'vehicleProductId',case when p_action in ('LINK','BOTH') then f.subject->>'productId' else null end);
end;
$function$;
