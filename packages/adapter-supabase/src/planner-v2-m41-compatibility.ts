import type { PlannerTarget, PlannerCapability } from '@compra-car/core/planner-v2';
import { normalizePlannerV2M2, PLANNER_V2_M2_SELECT } from './planner-v2-m2-compatibility';

/** Terminal payment correlation is NOT a semantic evidence equivalence certificate. */
export const PLANNER_V2_M41_SELECT = `with b as (${PLANNER_V2_M2_SELECT}),
certificates as (
 select j.id job_id,p.id::text product_id,p.mmv_id::text mmv_id,j.input->>'scope' evidence_revision,
  a.request_hash,r.id reservation_id,r.actual_cost_usd,
  'TERMINAL_PAID_NO_REPLAY_V1'::text contract,false satisfies_coverage,false authorizes_execution
 from public.agent_jobs j join public.products p on p.id::text=j.input->>'productId'
 join public.qa_execution_authorizations a on a.job_id=j.id and a.request_hash=j.input->>'hash'
 join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
 where j.status in ('COMPLETED','FAILED') and j.input->>'provider'='flight-paid'
  and j.input->>'mmvId'=p.mmv_id::text and nullif(j.input->>'scope','') is not null
  and r.status='COMPLETED' and r.actual_cost_usd is not null and r.actual_cost_usd>=0
  and (select count(*) from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')=1
)
select compatible_snapshot||jsonb_build_object('m41',jsonb_build_object(
 'version','PLANNER_V2_M41_READ_V1','certificates',coalesce((select jsonb_agg(to_jsonb(c) order by job_id) from certificates c),'[]'),
 'researchAttempts',coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'scope',j.input->'entityResearch',
  'status',j.status,'outcome',j.input#>>'{entityResearchReceipt,outcome}','evidence_revision',j.input->>'evidenceRevision',
  'paid',exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED'),
  'unknown',exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status in ('PENDING','UNKNOWN'))))
  from (select id,input,status from public.agent_jobs where input->>'provider'='entity-source-research' order by created_at desc,id limit 1000) j),'[]'),
 'authority',(select jsonb_build_object('authority',authority,'epoch',epoch,'revision',revision) from bootsy_authority.control where singleton)
)) as compatible_snapshot from b`;
type Row = Record<string, unknown>;
function row(v: unknown): Row {
  if (!v || typeof v !== 'object' || Array.isArray(v)) throw Error('M41_CONTEXT_INVALID');
  return v as Row;
}
export function normalizePlannerV2M41(input: unknown) {
  const envelope = row(input),
    m = row(envelope.m41);
  const versioned = m.version === 'PLANNER_V2_M43_READ_V1';
  if ((!versioned && m.version !== 'PLANNER_V2_M41_READ_V1') || !Array.isArray(m.certificates))
    throw Error('M41_CONTEXT_INVALID');
  const authority = row(m.authority);
  if (
    !(versioned ? ['V1', 'V2'] : ['V1']).includes(String(authority.authority)) ||
    !Number.isSafeInteger(authority.epoch) ||
    Number(authority.epoch) < 1 ||
    (versioned && (!Number.isSafeInteger(authority.revision) || Number(authority.revision) < 1))
  )
    throw Error('M41_AUTHORITY_INVALID');
  const compatible = normalizePlannerV2M2(input);
  const workers = compatible.context.workers as Row[];
  const researchReady = workers.some(
    (w) =>
      w.live === true &&
      Array.isArray(w.capabilities) &&
      w.capabilities.includes('ENTITY_SOURCE_RESEARCH_V1'),
  );
  const certificates = m.certificates.map(row);
  const researchAttempts = Array.isArray(m.researchAttempts) ? m.researchAttempts.map(row) : [];
  const classifications: { entity: string; goal: string; kind: string }[] = [];
  const targets = compatible.snapshot.targets.map((t): PlannerTarget => {
    const research = ['PRICE_RESEARCH', 'SPEC_RESEARCH', 'RESOLVE_IDENTITY', 'MM'].includes(t.goal);
    const supported =
      research &&
      (['MM', 'MMV', 'PRODUCT'].includes(t.entity.kind) ||
        (t.entity.kind === 'SOURCE_OPPORTUNITY' && t.goal === 'RESOLVE_IDENTITY'));
    const caps: PlannerCapability[] = supported
      ? [
          {
            id: 'ENTITY_SOURCE_RESEARCH',
            version: 'V1',
            goal: t.goal,
            scopes: [t.entity.kind],
            available: researchReady,
            requiresProduct: false,
            requiresCanonicalMy: false,
            financialClass: 'ZERO_PROVIDER',
          },
          ...t.capabilities,
        ]
      : [...t.capabilities];
    const paid = t.attempts.filter((a) => a.paidSendRecorded);
    const paidCorrelated =
      paid.length > 0 &&
      paid.every((a) =>
        certificates.some(
          (c) =>
            c.job_id === a.id &&
            c.contract === 'TERMINAL_PAID_NO_REPLAY_V1' &&
            c.satisfies_coverage === false &&
            c.authorizes_execution === false &&
            t.entity.kind === 'PRODUCT' &&
            c.product_id === t.entity.id &&
            c.evidence_revision &&
            c.request_hash &&
            c.reservation_id,
        ),
      );
    const blockers = [...(t.compatibilityBlockers ?? [])].map((b) => {
      if (b.code !== 'EVIDENCE_SCOPE_MAPPING_REQUIRED' || !paidCorrelated) return b;
      return {
        state: 'WAITING_EVIDENCE' as const,
        code: 'LEGACY_PAID_NO_REPLAY',
        recovery: {
          on: 'NEW_EVIDENCE' as const,
          notBefore: null,
          detail:
            'Terminal receipt bound to historical product/MMV; current semantic equivalence is unproven. Recover changed official evidence; no replay or coverage credit.',
        },
      };
    });
    if (supported)
      classifications.push({
        entity: t.entity.id,
        goal: t.goal,
        kind: researchReady ? 'ENTITY_RESEARCH_SUPPORTED' : 'WORKER_UPGRADE_REQUIRED',
      });
    if (paidCorrelated)
      classifications.push({
        entity: t.entity.id,
        goal: t.goal,
        kind: 'LEGACY_TERMINAL_NO_REPLAY_CERTIFIED',
      });
    const observed = researchAttempts
      .filter((a) => {
        const scope = row(a.scope);
        return (
          scope.version === 'ENTITY_SOURCE_RESEARCH_V1' &&
          scope.kind === t.entity.kind &&
          scope.id === t.entity.id &&
          scope.goal === t.goal
        );
      })
      .slice(0, 5)
      .map((a): PlannerTarget['attempts'][number] => {
        if (!['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED'].includes(String(a.status)))
          throw Error('M41_ATTEMPT_STATUS_INVALID');
        return {
          id: String(a.id),
          status: a.status as PlannerTarget['attempts'][number]['status'],
          evidenceRevision:
            typeof a.evidence_revision === 'string' ? a.evidence_revision : 'UNMAPPED',
          outcome:
            a.outcome === 'SOURCE_UNAVAILABLE'
              ? 'SOURCE_UNAVAILABLE'
              : a.outcome === 'SOURCE_INVESTIGATION_FAILED'
                ? 'INFRASTRUCTURE_FAILURE'
                : 'INSUFFICIENT_EVIDENCE',
          paidSendRecorded: a.paid === true,
          unknownReservation: a.unknown === true,
          retryAt: null,
          leaseValidUntil: null,
        };
      });
    if (observed.some((a) => a.status === 'RUNNING' || a.status === 'QUEUED'))
      blockers.push({
        state: 'WAITING_CAPABILITY',
        code: 'LIVE_EXECUTION_READ_REQUIRED',
        recovery: {
          on: 'CAPABILITY_CHANGE',
          notBefore: null,
          detail: 'Correlate the exact execution/lease before adoption; no second admission.',
        },
      });
    if (observed.some((a) => a.paidSendRecorded))
      blockers.push({
        state: 'RECONCILIATION_REQUIRED',
        code: 'ZERO_PROVIDER_CONTRACT_HAS_PAID_SEND',
        recovery: {
          on: 'FINANCIAL_RECONCILIATION',
          notBefore: null,
          detail: 'Investigate an unexpected send; this capability grants zero provider calls.',
        },
      });
    return {
      ...t,
      capabilities: caps,
      compatibilityBlockers: blockers,
      attempts: [...t.attempts, ...observed],
    };
  });
  return {
    ...compatible,
    snapshot: { ...compatible.snapshot, targets },
    m41: { researchReady, authority, certificates, classifications },
  };
}
