-- QA only. Additive semantic evidence verification; no catalog correction or financial change.
set local lock_timeout='3s';
set local statement_timeout='30s';
create function public.qa_source_identity_history(p_brand text,p_market text) returns jsonb language sql stable security definer set search_path='' as $f$
 select coalesce(jsonb_agg(x order by x->>'source',x->>'id'),'[]') from(
 select jsonb_build_object('id',id,'model',model,'version',official_version_label,'active',status='ACTIVE','source','MMV','modelYear',null) x
 from public.catalog_mmvs where public.qa_s28f_key(brand)=public.qa_s28f_key(p_brand) and market=p_market
 union all select jsonb_build_object('id',id::text,'model',model,'version',version,'active',is_active,'source','PRODUCT','modelYear',model_year)
 from public.products where public.qa_s28f_key(brand)=public.qa_s28f_key(p_brand) and p_market='BR') h
$f$;
create function public.qa_source_semantic_vehicle(doc jsonb,v jsonb,at_time timestamptz) returns jsonb language plpgsql immutable set search_path='' as $f$
declare e jsonb:=v->'semanticEvidence';ctx text;pos integer;mat text[];d date;ends_on date;max_year integer;yr integer;reason text;temporal text:='UNKNOWN';eligible boolean:=false;published timestamptz;
begin
 if at_time is null then raise exception 'SOURCE_SEMANTIC_TIME_REQUIRED';end if;
 ctx:=e->>'context';
 if ctx is null then
  if v->>'locator' ~ ':[0-9]{1,7}$' then pos:=substring(v->>'locator' from '([0-9]+)$')::integer;end if;
  if pos is null or pos<0 or pos>=length(coalesce(doc->>'text','')) then pos:=strpos(lower(doc->>'text'),lower((v->>'model')||' '||(v->>'version')))-1;end if;
  ctx:=case when pos>=0 then substring(doc->>'text' from greatest(1,pos-799) for 2000) else v->>'excerpt' end;
 end if;
 for mat in select regexp_matches(ctx,'(?:v[aá]lid[oa]s?\s+at[eé]|vig[eê]ncia\s+at[eé]|encerr[ao]u?\s+em|entre\M[^.]{0,90}?\me)\s*(?:os?\s+dias?\s*)?([0-9]{1,2})/([0-9]{1,2})/(20[0-9]{2})','gi') loop
  begin d:=make_date(mat[3]::integer,mat[2]::integer,mat[1]::integer);
   if ends_on is null or d<ends_on then ends_on:=d;end if;
  exception when datetime_field_overflow then return jsonb_build_object('eligible',false,'reason','INVALID_EVIDENCE_DATE');end;
 end loop;
 for mat in select regexp_matches(ctx,'(?:MY\s*|modelo\s+|ano\s*/\s*modelo\s*)(20[0-9]{2})(?:\s*/\s*(20[0-9]{2}))?','gi') loop
  yr:=greatest(mat[1]::integer,coalesce(mat[2],mat[1])::integer);max_year:=greatest(coalesce(max_year,yr),yr);
 end loop;
 if ends_on is not null and ((ends_on+1)::timestamp at time zone 'America/Sao_Paulo')<=at_time then reason:='EXPIRED_COMMERCIAL_CONDITIONS';temporal:='EXPIRED';
 elsif max_year is not null and max_year<extract(year from at_time at time zone 'UTC') then reason:='HISTORICAL_MODEL_YEAR_ONLY';temporal:='HISTORICAL';
 elsif ctx ~* '\m(historico|historical|descontinuad[oa]|foi lancad[oa]|era oferecid[oa])\M' then reason:='HISTORICAL_MENTION_ONLY';temporal:='HISTORICAL';
 elsif e->>'version' is distinct from 'SOURCE_SEMANTIC_VALIDATION_V1'
  or e->>'contextDigest' is distinct from encode(sha256(convert_to(ctx,'UTF8')),'hex') then reason:='PRIMARY_SCOPE_NOT_VERIFIED';
 elsif e->>'role' is distinct from 'MAIN' then reason:='NON_PRIMARY_'||coalesce(e->>'role','UNSCOPED');
 elsif position(' '||lower(regexp_replace((v->>'model')||' '||(v->>'version'),'[^[:alnum:]]+',' ','g'))||' ' in ' '||lower(regexp_replace(ctx,'[^[:alnum:]]+',' ','g'))||' ')=0 then reason:='IDENTITY_NOT_LITERAL_IN_SECTION';
 elsif e->>'sourceType'='MODEL_PAGE' and nullif(e->>'pageHeading','') is not null
  and position(' '||lower(regexp_replace(v->>'model','[^[:alnum:]]+',' ','g'))||' ' in ' '||lower(regexp_replace(e->>'pageHeading','[^[:alnum:]]+',' ','g'))||' ')=0
 then reason:='CROSS_MODEL_REFERENCE';
 elsif e->>'sourceType'='MEDIA_CENTER' then
  published:=(e->>'publishedAt')::timestamptz;
  if published is null or ctx !~* '\m(lan[cç]a|lan[cç]amento|estreia|apresenta|nova vers[aã]o|novo modelo|retorna|relan[cç]amento)\M' then reason:='CURRENT_LAUNCH_NOT_PROVEN';
  elsif published>at_time then reason:='ANNOUNCEMENT_NOT_YET_EFFECTIVE';temporal:='FUTURE';
  elsif at_time-published>interval '366 days' then reason:='HISTORICAL_PUBLICATION';temporal:='HISTORICAL';
  else eligible:=true;reason:='CURRENT_LAUNCH_ANNOUNCEMENT';temporal:='CURRENT';end if;
 else eligible:=true;reason:='CURRENT_PRIMARY_COMMERCIAL_IDENTITY';temporal:='CURRENT';
 end if;
 return jsonb_build_object('eligible',eligible,'reason',reason,'temporalStatus',temporal,'validUntil',ends_on);
exception when invalid_datetime_format or datetime_field_overflow or invalid_text_representation then
 return jsonb_build_object('eligible',false,'reason','INVALID_SEMANTIC_EVIDENCE');
end $f$;
create function public.qa_source_semantic_finding_status(p_finding uuid,p_at timestamptz) returns jsonb language plpgsql stable security definer set search_path='' as $f$
declare f public.agent_findings;s public.agent_source_snapshots;v jsonb;assessment jsonb;best jsonb;matches integer:=0;
begin
 select * into f from public.agent_findings where id=p_finding;
 if f.finding_type not in('NEW_MODEL','NEW_VERSION') or f.payload->>'sourceSnapshotId' is null then return jsonb_build_object('applies',false);end if;
 if f.payload->>'sourceSnapshotId' !~ '^[a-f0-9-]{36}$' then return jsonb_build_object('applies',true,'eligible',false,'reason','INVALID_SOURCE_SNAPSHOT');end if;
 select * into s from public.agent_source_snapshots where id=(f.payload->>'sourceSnapshotId')::uuid;
 if s.id is null or s.content_sha256 is distinct from f.payload->>'sourceSha256' then return jsonb_build_object('applies',true,'eligible',false,'reason','SOURCE_SNAPSHOT_INTEGRITY_REQUIRED');end if;
 for v in select value from jsonb_array_elements(coalesce(s.semantic_document->'vehicles','[]')) loop
  if lower(btrim(v->>'model'))=lower(btrim(f.subject->>'model')) and lower(btrim(v->>'version'))=lower(btrim(f.subject->>'officialVersionLabel')) then
   matches:=matches+1;assessment:=public.qa_source_semantic_vehicle(s.semantic_document,v,p_at);best:=coalesce(best,assessment);
   if assessment->>'eligible'='true' then return assessment||jsonb_build_object('applies',true);end if;
  end if;
 end loop;
 return coalesce(best,jsonb_build_object('eligible',false,'reason','SOURCE_IDENTITY_SCOPE_UNVERIFIED'))||jsonb_build_object('applies',true,'matches',matches);
end $f$;

-- Preserve the signature and body of the current reconciled review contract; inject only the shared source prerequisite.
do $patch$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_review_actionability(text,uuid)'::regprocedure);
 if original is distinct from $original$CREATE OR REPLACE FUNCTION public.qa_review_actionability(kind text, ref uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
declare f public.agent_findings;r public.agent_runs;c public.agent_review_cases;fc public.agent_fipe_mapping_candidates;
 pr public.products;v public.agent_spec_source_validities;d public.agent_spec_documents;m public.catalog_mmvs;
 proof jsonb;status text:='INVESTIGATING';reason text:='UNSUPPORTED_REVIEW_CONTRACT';actions jsonb:='[]';
 agent text;brand text;mid text;yr text;has_evidence boolean:=false;
begin
 if kind='CASE' then
  select * into c from public.agent_review_cases where id=ref;
  if c.id is null then reason:='NOT_FOUND';
  elsif c.status in('APPROVED','REJECTED') then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif exists(select from public.agent_findings where id::text=c.source_ref) then
   select id into ref from public.agent_findings where id::text=c.source_ref;
   return public.qa_review_actionability('FINDING',ref);
  elsif c.case_kind='SPEC_SOURCE_VALIDITY' then
   agent:='SPEC_INTELLIGENCE';
   select * into v from public.agent_spec_source_validities where source_review_case_id=c.id;
   select * into d from public.agent_spec_documents where id=v.source_document_id;
   select * into r from public.agent_runs where id=v.source_run_id;
   select * into pr from public.products where id::text=r.input->>'targetProductId';
   brand:=v.brand;
   if v.status='PENDING' and r.status='COMPLETED' and pr.is_active and pr.mmv_id=v.mmv_id
    and pr.brand=v.brand and pr.model=v.model and pr.version=v.version_label
    and pr.model_year between v.valid_from_my and v.checked_through_my
    and d.source_authority='MANUFACTURER' and d.content_sha256=v.source_scope_sha256
    and c.source_snapshot_fingerprint=d.content_sha256 and r.input->>'pdfSha256'=d.content_sha256
    and (v.section_scope='EQUIPMENT_5_COL' or r.input->>'pdfUrl'=d.source_url)
    and public.qa_commercial_url_allowed(v.brand,d.source_url)
    and exists(select from public.catalog_mmvs where id=v.mmv_id and status='ACTIVE' and market='BR')
    and exists(select from public.catalog_mmv_model_years where mmv_id=v.mmv_id and model_year=pr.model_year and status='ACTIVE')
   then status:='READY';reason:='VERIFIED_SPEC_DOCUMENT';actions:='["ACCEPT","REJECT"]';
   else reason:='SPEC_DOCUMENT_APPLICABILITY_REQUIRED';end if;
  end if;
 elsif kind='FIPE' then
  agent:='FIPE_DISCOVERY';
  select * into fc from public.agent_fipe_mapping_candidates where id=ref;
  select * into m from public.catalog_mmvs where id=fc.mmv_id;brand:=m.brand;
  if fc.id is null then reason:='NOT_FOUND';
  elsif fc.decision in('ACCEPT','REJECT') then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif m.status='ACTIVE' and fc.fipe_code ~ '^[0-9]{6}-[0-9]$' and length(coalesce(fc.fipe_model_label,''))>2
   and fc.source_url ~ '^https://' and fc.evidence is not null and fc.evidence<>'{}'::jsonb
   and exists(select from public.agent_dependency_nodes where node_key='fipe-candidate:'||fc.id and state in('READY','APPLIED'))
   and not public.qa_runtime_fipe_conflict(fc.mmv_id,fc.fipe_code)
  then status:='HUMAN';reason:='FIPE_CORRESPONDENCE_REVIEW';actions:='["ACCEPT","REJECT"]';
  else reason:='FIPE_IDENTITY_OR_DEPENDENCY_EVIDENCE_REQUIRED';end if;
 elsif kind='FINDING' then
  select * into f from public.agent_findings where id=ref;
  select * into r from public.agent_runs where id=f.run_id;agent:=r.agent_type;brand:=coalesce(f.subject->>'brand',r.brand);
  mid:=coalesce(f.subject->>'mmvId',f.proposal->>'mmvId');yr:=coalesce(f.subject->>'modelYear',f.proposal->>'modelYear');
  select exists(select from public.agent_evidence e where e.finding_id=f.id and length(coalesce(e.excerpt,''))>10
   and e.source_url ~ '^https://' and length(coalesce(e.evidence_fingerprint,''))>=16) into has_evidence;
  if f.id is null then reason:='NOT_FOUND';
  elsif exists(select from public.agent_reviews where finding_id=f.id and decision in('ACCEPT','REJECT'))
   or exists(select from public.agent_review_cases where source_ref=f.id::text and status in('APPROVED','REJECTED'))
  then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif r.status is distinct from 'COMPLETED' then reason:='INVESTIGATION_NOT_COMPLETE';
  elsif r.agent_type='FIPE_DISCOVERY' then
   reason:=case when exists(select from public.agent_fipe_mapping_candidates c
    where c.id::text=coalesce(f.proposal->>'candidateId',f.subject->>'candidateId'))
    then 'FIPE_CANDIDATE_OWNS_REVIEW' else 'FIPE_CANDIDATE_EVIDENCE_REQUIRED' end;
  elsif r.agent_type='PRICE_INTELLIGENCE' then
   if f.finding_type not in('NEW_PRICE','PRICE_CHANGE') then reason:='COMMERCIAL_IDENTITY_EVIDENCE_REQUIRED';
   else
    proof:=public.qa_price_review_contract(f.id);
    select * into pr from public.products where id::text=f.subject->>'productId';
    if proof->>'verified'='true' and proof->>'validNow'='true' and f.proposal->>'currencyCode'='BRL'
     and proof->>'observedAmount'=f.proposal->>'amount' and pr.is_active and pr.mmv_id::text=mid
     and pr.model_year::text=yr and (f.subject->>'mmvIdentity' is null or f.subject->>'mmvIdentity'=mid)
     and (f.payload->>'observedAmount' is null or (f.payload->>'observedAmount')::numeric=(f.proposal->>'amount')::numeric)
     and (f.payload->'ambiguityReasons' is null or f.payload->'ambiguityReasons'='[]'::jsonb)
     and (proof#>>'{period,myApplicabilityVerified}'='true' or exists(select from public.catalog_mmv_model_years
      where mmv_id=pr.mmv_id and model_year=pr.model_year and status='ACTIVE'))
     and exists(select from public.catalog_mmvs where id=pr.mmv_id and status='ACTIVE' and market='BR')
     and not exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount=(f.proposal->>'amount')::numeric)
    then status:='READY';reason:='VERIFIED_COMMERCIAL_PRICE';actions:='["ACCEPT","REJECT"]';
    elsif proof#>>'{period,applicability,canConfirm}'='true'
     and jsonb_array_length(coalesce(proof#>'{period,applicability,choices}','[]'))>0
    then status:='HUMAN';reason:='PRICE_MY_CONFIRMATION';actions:='["CONFIRM_MY","REJECT"]';
    else reason:=coalesce(proof->>'reason','COMMERCIAL_EVIDENCE_REQUIRED');end if;
   end if;
  elsif r.agent_type in('PRODUCT_YEAR','MODEL_YEAR') then
   if r.agent_type='PRODUCT_YEAR' and f.finding_type='NEW_PRODUCT_YEAR'
    and f.proposal->>'action'='STAGE_PRODUCT_YEAR' and yr ~ '^20[0-9]{2}$'
    and f.subject->>'modelYear'=f.proposal->>'modelYear' and has_evidence
    and exists(select from public.agent_evidence e where e.finding_id=f.id and e.excerpt ~ ('(^|[^0-9])'||yr||'([^0-9]|$)')
     and (public.qa_commercial_url_allowed(brand,e.source_url) or (e.source_type='FIPE'
      and public.qa_s28l_fipe_year_allowed(mid::uuid,yr::int))))
    and exists(select from public.catalog_mmvs where id::text=mid and status='ACTIVE' and market='BR')
    and not exists(select from public.agent_findings newer join public.agent_runs nr on nr.id=newer.run_id
     where newer.subject_key is not distinct from f.subject_key and newer.created_at>f.created_at
      and nr.agent_type='PRODUCT_YEAR' and nr.status='COMPLETED')
   then status:='READY';reason:='SCOPED_MODEL_YEAR_PROPOSAL';actions:='["ACCEPT","REJECT"]';
   else reason:='LITERAL_MODEL_YEAR_OR_IDENTITY_REQUIRED';end if;
  elsif r.agent_type in('MMV_DISCOVERY','BRAND_CONNECTOR') and f.finding_type in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV') then
   if has_evidence and nullif(btrim(f.subject->>'model'),'') is not null
    and (f.subject->>'productId' is null or exists(select from public.products where id::text=f.subject->>'productId' and is_active and mmv_id is null))
    and coalesce(f.payload->>'reasonCode','')<>'GENERATION_CHANGE_REVIEW'
   then status:='HUMAN';reason:='COMMERCIAL_IDENTITY_OPTIONS';actions:='["RESOLVE_MMV","REJECT"]';
   else reason:='COMMERCIAL_IDENTITY_EVIDENCE_REQUIRED';end if;
  elsif r.agent_type='SPEC_INTELLIGENCE' then
   -- Pilot value contracts are intentionally not broadened to other targets.
   if f.finding_type='UNMATCHED_SPEC' and (lower(r.brand)='ford' or public.qa_review_verified_spec(f.id)) and has_evidence
    and f.payload->>'reasonCode' in('SPEC_NEW','SPEC_AMBIGUOUS') and f.proposal->>'reviewOnly'='true'
    and f.proposal->>'action' in('SPEC_NEW','SPEC_AMBIGUOUS') and f.proposal->>'kind' in('binary','numeric')
    and length(coalesce(f.proposal->>'sourceLabel','')) between 1 and 300
    and exists(select from public.specs where is_active and type=f.proposal->>'kind')
   then status:='HUMAN';reason:='VERIFIED_SPEC_DICTIONARY_OPTIONS';actions:='["CANONICALIZE_SPEC","REJECT"]';
   else reason:='SCOPED_SPEC_EVIDENCE_OR_SUPPORTED_DECISION_REQUIRED';end if;
  end if;
 else raise exception 'INVALID_REVIEW_ENTITY_KIND';end if;
 return jsonb_build_object('revision','ACTIONABLE_REVIEW_V1','status',status,'reason',reason,'actions',actions,
  'agent',agent,'brand',brand,'recovery',case when status='INVESTIGATING' then 'NEW_VERIFIED_SOURCE_OR_CANONICAL_EVIDENCE_THEN_EXISTING_PLANNER' end);
exception when invalid_text_representation or numeric_value_out_of_range then
 return jsonb_build_object('revision','ACTIONABLE_REVIEW_V1','status','INVESTIGATING','reason','MALFORMED_REVIEW_EVIDENCE','actions','[]'::jsonb,
  'agent',agent,'brand',brand,'recovery','VALIDATED_REEXTRACTION');
end $function$
$original$ then raise exception 'SOURCE_REVIEW_CONTRACT_CHANGED';end if;
 modified:=replace(original,E'\nbegin\n',E'\nbegin\n'||$guard$
 if kind='FINDING' and public.qa_review_active(kind,ref) then
  proof:=public.qa_source_semantic_finding_status(ref,statement_timestamp());
  if proof->>'applies'='true' and proof->>'eligible'='false' then
   select * into f from public.agent_findings where id=ref;
   return jsonb_build_object('revision','ACTIONABLE_REVIEW_V1','status','INVESTIGATING','reason',proof->>'reason','actions','[]'::jsonb,
    'agent','MMV_DISCOVERY','brand',f.subject->>'brand','recovery','CURRENT_PRIMARY_SOURCE_OR_CANONICAL_HISTORY_RECONCILIATION');
  end if;
 end if;
$guard$);
 if modified=original then raise exception 'SOURCE_REVIEW_GATE_ANCHOR_MISSING';end if;execute modified;
end $patch$;

create function public.qa_source_semantic_insert_guard() returns trigger language plpgsql security definer set search_path='' as $f$
declare s public.agent_source_snapshots;v jsonb;ok boolean:=false;check_result jsonb;
begin
 if new.finding_type not in('NEW_MODEL','NEW_VERSION') or new.payload->>'sourceSnapshotId' is null then return new;end if;
 select * into s from public.agent_source_snapshots where id=(new.payload->>'sourceSnapshotId')::uuid;
 if s.id is null or s.content_sha256 is distinct from new.payload->>'sourceSha256' then raise exception 'SOURCE_SNAPSHOT_INTEGRITY_REQUIRED';end if;
 for v in select value from jsonb_array_elements(coalesce(s.semantic_document->'vehicles','[]')) loop
  if lower(btrim(v->>'model'))=lower(btrim(new.subject->>'model')) and lower(btrim(v->>'version'))=lower(btrim(new.subject->>'officialVersionLabel')) then
   check_result:=public.qa_source_semantic_vehicle(s.semantic_document,v,statement_timestamp());
   ok:=ok or coalesce((check_result->>'eligible')::boolean,false);
  end if;
 end loop;
 if not ok then raise exception 'SOURCE_CURRENT_PRIMARY_EVIDENCE_REQUIRED: %',coalesce(check_result->>'reason','IDENTITY_NOT_PROVEN');end if;
 return new;
end $f$;
create trigger source_semantic_new_identity_guard before insert on public.agent_findings for each row execute function public.qa_source_semantic_insert_guard();
revoke all on function public.qa_source_semantic_insert_guard() from public,anon,authenticated,service_role;
revoke all on function public.qa_source_identity_history(text,text) from public,anon,authenticated;
revoke all on function public.qa_source_semantic_vehicle(jsonb,jsonb,timestamptz) from public,anon,authenticated;
revoke all on function public.qa_source_semantic_finding_status(uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.qa_source_identity_history(text,text), public.qa_source_semantic_vehicle(jsonb,jsonb,timestamptz),public.qa_source_semantic_finding_status(uuid,timestamptz) to service_role;

