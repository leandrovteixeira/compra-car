create table public.spec_extraction_rules (
  id uuid primary key default gen_random_uuid(),
  revision integer not null default 1 check (revision > 0),
  brand text not null,
  structure text not null,
  method text not null check (method in ('PDF_VERIFIED_TEXT','HTML_CAPTURE')),
  anchor text not null,
  spec_id bigint not null references public.specs(id),
  transform text not null check (transform in ('PT_INTEGER','PRESENCE','SCALE_OPTION','WHEEL_DIAMETER','TIRE_WIDTH')),
  rule jsonb not null,
  source_finding_id uuid not null references public.agent_findings(id),
  actor_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(brand,structure,method,anchor,spec_id,transform,revision)
);
alter table public.spec_extraction_rules enable row level security;
revoke all on public.spec_extraction_rules from public,anon,authenticated,service_role;
grant select on public.spec_extraction_rules to service_role;

create function public.s27_teach_spec_extraction(
  p_finding uuid,p_fingerprint text,p_target bigint,p_rule jsonb,p_actor uuid,
  p_link boolean,p_numeric numeric,p_present boolean,p_measurement text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  f public.agent_findings; r public.agent_runs; s public.specs; origin jsonb;
  rule_id uuid; learned public.spec_extraction_rules; v_method text; v_structure text;
  v_key text; v_command jsonb; v_case public.agent_review_cases;
  v_event public.agent_decision_events; v_receipt jsonb; v_link_receipt jsonb;
begin
  if current_setting('request.jwt.claims',true)::jsonb->>'role' is distinct from 'service_role'
    or not exists(select 1 from public.profiles where id=p_actor and status='active'
      and lower(role::text) in ('admin','master')) then raise exception 'OPERATOR_NOT_AUTHORIZED'; end if;
  select * into f from public.agent_findings where id=p_finding for update;
  select * into r from public.agent_runs where id=f.run_id;
  origin:=public.s27_operator_spec_source(f,r);
  if origin is null or f.fingerprint is distinct from p_fingerprint or not f.requires_review
    or exists(select 1 from public.agent_reviews where finding_id=p_finding and decision='REJECT')
  then raise exception 'OPERATOR_SPEC_FINDING_INELIGIBLE'; end if;
  v_method:=case origin->>'kind' when 'OFFICIAL_HTML' then 'HTML_CAPTURE' else 'PDF_VERIFIED_TEXT' end;
  if v_method='PDF_VERIFIED_TEXT' and (r.run_mode is distinct from 'OPERATOR_DOCUMENT_INBOX_VALIDATION'
    or f.payload->>'extractionVerified' is distinct from 'true'
    or not exists(select 1 from public.agent_evidence e where e.finding_id=f.id
      and e.source_type='OPERATOR_DOCUMENT' and e.excerpt=f.payload->>'sourceExcerpt')
    or coalesce(r.summary->>'correctedClaims','0')='0')
  then raise exception 'OPERATOR_EXTRACTION_UNVERIFIED_SOURCE'; end if;
  v_structure:=case v_method when 'HTML_CAPTURE' then 'configurator-full-capture-v1' else 'operator-verified-pdf' end;
  select * into s from public.specs where id=p_target and is_active=true for share;
  if not found or p_rule->>'method' is distinct from v_method
    or p_rule->>'structure' is distinct from v_structure
    or p_rule#>>'{target,code}' is distinct from s.code
    or p_rule#>>'{target,kind}' is distinct from s.type::text
    or (s.type='numeric' and lower(coalesce(p_rule#>>'{target,unit}',''))<>lower(coalesce(s.unit,'')))
    or p_rule->>'excerpt' is distinct from f.payload->>'sourceExcerpt'
    or length(btrim(coalesce(p_rule->>'anchor',''))) not between 1 and 200
  then raise exception 'OPERATOR_EXTRACTION_RULE_INVALID'; end if;
  v_key:=format('s27:spec-extraction:%s:%s:%s',f.id,s.id,
    case when p_link then 'BOTH' else 'LEARN' end);
  v_command:=jsonb_build_object('rule',p_rule,'link',coalesce(p_link,false),
    'numericValue',case when p_link then p_numeric end,
    'isPresent',case when p_link then p_present end,
    'measurementMethod',case when p_link then p_measurement end);
  select * into v_event from public.agent_decision_events where idempotency_key=v_key;
  if found then
    if v_event.actor_id is distinct from p_actor
      or v_event.snapshot_fingerprint is distinct from p_fingerprint
      or v_event.effect_receipt->'command' is distinct from v_command
    then raise exception 'OPERATOR_EXTRACTION_IDEMPOTENCY_CONFLICT'; end if;
    return v_event.effect_receipt->'result';
  end if;
  insert into public.spec_extraction_rules(brand,structure,method,anchor,spec_id,transform,rule,source_finding_id,actor_id)
    values(r.brand,v_structure,v_method,lower(btrim(p_rule->>'anchor')),s.id,p_rule->>'transform',
      (p_rule-'excerpt')||jsonb_build_object('evidence',jsonb_build_object('sha256',origin->>'sha',
      'url',origin->>'url','locator',coalesce(origin->>'page','equipamentos de série'))),f.id,p_actor)
    on conflict do nothing returning id into rule_id;
  if rule_id is null then
    select * into learned from public.spec_extraction_rules x where x.brand=r.brand
      and x.structure=v_structure and x.method=v_method and x.anchor=lower(btrim(p_rule->>'anchor'))
      and x.spec_id=s.id and x.transform=p_rule->>'transform' and x.revision=1;
    if not found or (learned.rule-'evidence') is distinct from (p_rule-'excerpt') then
      raise exception 'OPERATOR_EXTRACTION_RULE_CONFLICT';
    end if;
    rule_id:=learned.id;
  end if;
  if p_link then
    v_link_receipt:=public.s27_operator_spec_decision(p_finding,p_fingerprint,p_target,'LINK',p_numeric,p_present,p_measurement,p_actor);
  end if;
  insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
    source_snapshot_fingerprint,source_observed_at,status)
  values(v_key,'SPEC_VALUE_REVIEW','AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,'WAITING')
  returning * into v_case;
  v_receipt:=jsonb_build_object('status','APPROVED','ruleId',rule_id);
  insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,
    action,resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt,note)
  values(v_case.id,v_case.revision,f.fingerprint,'APPROVE','APPROVED',p_actor,v_key,'SPEC_FIELD',s.id::text,
    jsonb_build_object('command',v_command,'result',v_receipt,'linkReceipt',v_link_receipt,
      'source',origin), 'Regra de extração aprovada pelo operador');
  update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now()
    where id=v_case.id;
  return v_receipt;
end;
$$;
revoke all on function public.s27_teach_spec_extraction(uuid,text,bigint,jsonb,uuid,boolean,numeric,boolean,text) from public,anon,authenticated;
grant execute on function public.s27_teach_spec_extraction(uuid,text,bigint,jsonb,uuid,boolean,numeric,boolean,text) to service_role;
