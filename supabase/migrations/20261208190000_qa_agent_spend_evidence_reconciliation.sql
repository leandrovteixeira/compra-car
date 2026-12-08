-- QA ONLY: settlement requires attributable evidence; estimates are never invoices.
-- Existing UNKNOWN reservations and their held amounts remain unchanged.
create table public.qa_agent_spend_evidence (
  id uuid primary key default gen_random_uuid(),
  reservation_id uuid not null unique references public.agent_spend_reservations(id),
  evidence_kind text not null check (evidence_kind in ('PROVIDER_USAGE','OPERATOR_CONFIRMED_OPENAI_USAGE','PROVIDER_NO_CHARGE','PROVEN_NOT_SENT')),
  external_reference text not null,
  evidence_uri text,
  attested_by uuid,
  confirmed_cost_usd numeric(18,6) not null check (confirmed_cost_usd >= 0),
  recorded_at timestamptz not null default now(),
  constraint qa_spend_evidence_reference_nonblank check (length(btrim(external_reference)) between 8 and 512),
  constraint qa_spend_evidence_zero_proof check (
    (evidence_kind in ('PROVIDER_NO_CHARGE','PROVEN_NOT_SENT') and confirmed_cost_usd=0)
    or evidence_kind in ('PROVIDER_USAGE','OPERATOR_CONFIRMED_OPENAI_USAGE')
  ),
  constraint qa_spend_evidence_operator_attestation check (
    evidence_kind <> 'OPERATOR_CONFIRMED_OPENAI_USAGE' or attested_by is not null
  ),
  constraint qa_spend_evidence_uri_required check (
    evidence_kind not in ('PROVIDER_USAGE','PROVIDER_NO_CHARGE') or
    length(btrim(coalesce(evidence_uri,''))) >= 12
  )
);
create unique index qa_spend_evidence_external_unique
  on public.qa_agent_spend_evidence(evidence_kind,external_reference);
create index qa_spend_evidence_recorded_idx
  on public.qa_agent_spend_evidence(recorded_at desc);
alter table public.qa_agent_spend_evidence enable row level security;

-- Trusted service only. The caller must verify the evidence externally before
-- passing a provider receipt or an operator's documented attestation.
create function public.qa_agent_spend_settle_with_evidence(
  p_reservation_id uuid,
  p_cost_usd numeric,
  p_evidence_kind text,
  p_external_reference text,
  p_evidence_uri text default null,
  p_attested_by uuid default null
) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  r public.agent_spend_reservations;
  evidence public.qa_agent_spend_evidence;
  settlement_source text;
  remaining numeric;
begin
  if p_reservation_id is null
    or p_cost_usd is null or p_cost_usd < 0
    or p_evidence_kind not in ('PROVIDER_USAGE','OPERATOR_CONFIRMED_OPENAI_USAGE','PROVIDER_NO_CHARGE','PROVEN_NOT_SENT')
    or length(btrim(coalesce(p_external_reference,''))) not between 8 and 512
    or (p_evidence_kind in ('PROVIDER_USAGE','PROVIDER_NO_CHARGE')
        and length(btrim(coalesce(p_evidence_uri,''))) < 12)
    or (p_evidence_kind='OPERATOR_CONFIRMED_OPENAI_USAGE' and p_attested_by is null)
    or (p_evidence_kind in ('PROVIDER_NO_CHARGE','PROVEN_NOT_SENT') and p_cost_usd<>0)
  then raise exception 'COST_EVIDENCE_INVALID'; end if;

  -- Lock order matches reconciliation: budget first, reservation second.
  select * into r from public.agent_spend_reservations where id=p_reservation_id;
  if not found or r.budget_key not like 'qa:%' then
    raise exception 'COST_RECONCILIATION_SCOPE_DENIED'; end if;
  perform 1 from public.agent_spend_budgets where budget_key=r.budget_key for update;
  select * into r from public.agent_spend_reservations where id=p_reservation_id for update;

  select * into evidence from public.qa_agent_spend_evidence
    where reservation_id=p_reservation_id;
  if found then
    if evidence.evidence_kind=p_evidence_kind
      and evidence.external_reference=p_external_reference
      and evidence.confirmed_cost_usd=p_cost_usd
      and evidence.evidence_uri is not distinct from p_evidence_uri
      and evidence.attested_by is not distinct from p_attested_by
    then
      return jsonb_build_object('evidenceId',evidence.id,'status','COMPLETED',
        'idempotent',true,'confirmedCostUsd',evidence.confirmed_cost_usd);
    end if;
    raise exception 'COST_ALREADY_RECONCILED'; end if;
  if r.status <> 'UNKNOWN' then raise exception 'COST_RECONCILIATION_INVALID_STATE'; end if;
  if p_cost_usd > r.amount_usd then raise exception 'COST_RECONCILIATION_OVERAGE_REVIEW'; end if;

  settlement_source := case when p_evidence_kind='OPERATOR_CONFIRMED_OPENAI_USAGE'
    then 'OPERATOR_CONFIRMED_OPENAI_USAGE' else 'PROVIDER_USAGE' end;

  -- Under the same transaction, update retained balance and seal evidence.
  remaining := public.agent_spend_reconcile(p_reservation_id,p_cost_usd,settlement_source);
  insert into public.qa_agent_spend_evidence(
    reservation_id,evidence_kind,external_reference,evidence_uri,
    attested_by,confirmed_cost_usd
  ) values (
    p_reservation_id,p_evidence_kind,p_external_reference,p_evidence_uri,
    p_attested_by,p_cost_usd
  ) returning * into evidence;
  return jsonb_build_object('evidenceId',evidence.id,'status','COMPLETED',
    'idempotent',false,'confirmedCostUsd',p_cost_usd,'committedUsd',remaining);
end;
$$;

-- Read-only reconciliation inbox. A matching usage estimate is advisory,
-- not a substitute for a provider statement.
create function public.qa_agent_spend_unresolved()
returns table (
  reservation_id uuid,budget_key text,job_id uuid,run_id uuid,
  reserved_usd numeric,created_at timestamptz,
  status text,estimated_usd numeric,input_tokens bigint,
  output_tokens bigint,web_searches bigint
)
language sql stable security definer set search_path='' as $$
  select r.id,r.budget_key,r.job_id,j.run_id,r.amount_usd,
    r.created_at,r.status,u.estimated,u.input_tokens,u.output_tokens,u.web_searches
  from public.agent_spend_reservations r
  left join public.agent_jobs j on j.id=r.job_id
  left join lateral (
    select sum(e.estimated_cost_usd) estimated,
      sum(e.input_tokens)::bigint input_tokens,
      sum(e.output_tokens)::bigint output_tokens,
      sum(e.web_search_count)::bigint web_searches
    from public.agent_ai_usage_events e
    where (r.job_id is not null and e.job_id=r.job_id)
       or (j.run_id is not null and (e.run_id=j.run_id or e.intended_run_id=j.run_id))
  ) u on true
  where r.status='UNKNOWN' and r.budget_key like 'qa:%'
  order by r.created_at desc;
$$;

revoke all on public.qa_agent_spend_evidence from public,anon,authenticated;
revoke all on function public.qa_agent_spend_settle_with_evidence(uuid,numeric,text,text,text,uuid),
  public.qa_agent_spend_unresolved() from public,anon,authenticated;
grant select,insert on public.qa_agent_spend_evidence to service_role;
grant execute on function public.qa_agent_spend_settle_with_evidence(uuid,numeric,text,text,text,uuid),
  public.qa_agent_spend_unresolved() to service_role;
