import { readFileSync } from 'node:fs';
import { describe, it, expect, vi } from 'vitest';
import { preparePlannerM3Frame } from '../src/planner-v2-m3-ledger';
import { createPlannerM3LedgerAdapter } from '../src/planner-v2-m3-adapter';
import { PLANNER_V2_M3_SELECT, PLANNER_V2_M3_SNAPSHOT_BODY } from '../src/planner-v2-m3-reader';
import type { PlannerV2LedgerDecision } from '@compra-car/contracts';
const baseline = JSON.parse(
  readFileSync(
    new URL('../../../docs/agents/receipts/planner-v2-m2-compatible-qa.json', import.meta.url),
    'utf8',
  ),
);
function input(history: unknown[] = []) {
  return {
    ...structuredClone(baseline),
    m3: {
      version: 'PLANNER_V2_M3_READ_V1',
      capturedAt: baseline.snapshot.capturedAt,
      frontier: [],
      history,
    },
  };
}
const projections = (f: ReturnType<typeof preparePlannerM3Frame>) =>
  f.items
    .filter((i) => i.kind === 'PROJECTION')
    .map((i) => i.data.decision as PlannerV2LedgerDecision);
describe('M3 shadow ledger backfill contract', () => {
  it('keeps the installed read boundary identical to the adapter with no direct private access', () => {
    const sql = readFileSync(
      new URL(
        '../../../supabase/migrations/20261231161940_qa_planner_v2_m3_snapshot_boundary.sql',
        import.meta.url,
      ),
      'utf8',
    );
    const normalizeSql = (value: string) =>
      value
        .trim()
        .split(/('(?:''|[^'])*')/g)
        .map((part, i) => (i % 2 ? part : part.replace(/\s+/g, ' ')))
        .join('');
    expect(normalizeSql(sql.split('$read$')[1]!)).toBe(normalizeSql(PLANNER_V2_M3_SNAPSHOT_BODY));
    expect(PLANNER_V2_M3_SELECT).toBe('select public.qa_planner_v2_m3_snapshot() as m3_snapshot');
  });
  it('is deterministic and retains all 707 projections with 541 unique owners', () => {
    const a = preparePlannerM3Frame(input()),
      b = preparePlannerM3Frame(input());
    expect(a).toEqual(b);
    expect(a.summary.canonicalProjections).toBe(707);
    expect(a.summary.obligations).toBe(541);
    const rows = projections(a);
    expect(new Set(rows.filter((d) => d.isObligation).map((d) => d.goalKey)).size).toBe(541);
  });
  it('covers all entities including MM/MMV without products, with no orphan projection', () => {
    const rows = projections(preparePlannerM3Frame(input()));
    const keys = new Set(rows.filter((d) => d.isObligation).map((d) => d.goalKey));
    expect(rows.every((d) => keys.has(d.goalKey))).toBe(true);
    expect(new Set(rows.map((d) => d.entity.kind))).toEqual(
      new Set(['BRAND', 'MM', 'MMV', 'MMV_MY', 'PRODUCT', 'SOURCE_OPPORTUNITY']),
    );
  });
  it('completed jobs, checkpoints and outcomes are historical references, never proof', () => {
    const a = preparePlannerM3Frame(input());
    const b = preparePlannerM3Frame(
      input([
        {
          kind: 'JOB',
          id: 'old-job',
          data: {
            status: 'COMPLETED',
            outcome: 'APPLIED',
            checkpoint: { done: true },
            product_id: '1173',
            job_type: 'SPEC_INTELLIGENCE',
          },
        },
      ]),
    );
    expect(projections(b)).toEqual(projections(a));
    expect(b.items.find((x) => x.kind === 'HISTORY')!.data.satisfactionProof).toBe(false);
  });
  it('preserves UNKNOWN separately even if canonical coverage is already satisfied', () => {
    const f = preparePlannerM3Frame(
      input([{ kind: 'RESERVATION', id: 'r', data: { status: 'UNKNOWN', job_id: 'missing' } }]),
    );
    const rows = projections(f),
      r = rows.find((x) => x.goal === 'RECONCILE_FINANCIAL_EXPOSURE')!;
    expect(r.state).toBe('RECONCILIATION_REQUIRED');
    expect(r.financialReconciliationRequired).toBe(true);
    expect(r.satisfaction).toBeNull();
    expect(rows.some((x) => x.state === 'SATISFIED')).toBe(true);
  });
  it('keeps all seven disabled handoffs waiting on policy without enabling them', () => {
    const f = preparePlannerM3Frame(
      input(
        Array.from({ length: 7 }, (_, i) => ({
          kind: 'HANDOFF',
          id: String(i),
          data: { dispatch_enabled: false, status: 'PENDING', brand: 'GWM' },
        })),
      ),
    );
    expect(projections(f).filter((x) => x.goal === 'RECOVER_LEGACY_HANDOFF')).toHaveLength(7);
    expect(
      projections(f)
        .filter((x) => x.goal === 'RECOVER_LEGACY_HANDOFF')
        .every((x) => x.state === 'WAITING_POLICY'),
    ).toBe(true);
  });
  it('tracks unassociated live reviews without inventing an actionable human decision', () => {
    const f = preparePlannerM3Frame(
      input([{ kind: 'REVIEW', id: 'FINDING:x', data: { cached_status: 'HUMAN' } }]),
    );
    const r = projections(f).find((x) => x.goal === 'ASSOCIATE_REVIEW')!;
    expect(r.state).toBe('WAITING_DEPENDENCY');
    expect(r.actionability).toBe('NONE');
    expect(r.recovery[0]!.on).toBe('FACT_CHANGE');
  });
  it('does not reopen an already decided unassociated review as pending', () => {
    const f = preparePlannerM3Frame(
      input([{ kind: 'REVIEW', id: 'FINDING:x', data: { cached_status: 'DECIDED' } }]),
    );
    expect(projections(f).filter((x) => x.goal === 'ASSOCIATE_REVIEW')).toHaveLength(0);
  });
  it('correlates evidence through exact finding/run/job IDs and preserves ambiguous history', () => {
    const f = preparePlannerM3Frame(
      input([
        {
          kind: 'JOB',
          id: 'job',
          data: {
            run_id: 'run',
            product_id: '1173',
            job_type: 'SPEC_INTELLIGENCE',
            status: 'COMPLETED',
          },
        },
        { kind: 'FINDING', id: 'f', data: { run_id: 'run' } },
        { kind: 'EVIDENCE', id: 'e', data: { finding_id: 'f' } },
        { kind: 'EVIDENCE', id: 'other', data: { finding_id: 'absent' } },
      ]),
    );
    const mapped = f.items.find((x) => x.key === '1:EVIDENCE:e')!;
    expect((mapped.data.goalKeys as string[]).length).toBeGreaterThan(0);
    expect(f.items.find((x) => x.key === '1:EVIDENCE:other')!.data.correlation).toBe(
      'UNMAPPED_HISTORICAL_REFERENCE',
    );
  });
  it('never adopts queued/running jobs based only on their status', () => {
    const f = preparePlannerM3Frame(
      input([{ kind: 'JOB', id: 'running', data: { status: 'RUNNING', brand: 'GWM' } }]),
    );
    expect(projections(f).find((x) => x.goal === 'ADOPT_EXISTING_EXECUTION')!.state).toBe(
      'WAITING_CAPABILITY',
    );
  });
  it('preserves the 167 missing scopes and seven uncertified contracts on the approved M2 frame', () => {
    const rows = projections(preparePlannerM3Frame(input())).filter(
      (d) => d.state === 'WAITING_CAPABILITY',
    );
    expect(rows).toHaveLength(174);
    expect(
      rows.filter((d) =>
        d.blockers.some((b) =>
          ['EVIDENCE_SCOPE_MAPPING_REQUIRED', 'LIVE_EXECUTION_READ_REQUIRED'].includes(b.code),
        ),
      ),
    ).toHaveLength(7);
    expect(
      rows.filter(
        (d) =>
          !d.blockers.some((b) =>
            ['EVIDENCE_SCOPE_MAPPING_REQUIRED', 'LIVE_EXECUTION_READ_REQUIRED'].includes(b.code),
          ),
      ),
    ).toHaveLength(167);
  });
  it('rejects duplicate historical identity and mismatched MVCC capture', () => {
    const h = { kind: 'REVIEW', id: 'r', data: {} };
    expect(() => preparePlannerM3Frame(input([h, h]))).toThrow('DUPLICATE_HISTORY');
    const raw = input();
    raw.m3.capturedAt = '2026-01-01';
    expect(() => preparePlannerM3Frame(raw)).toThrow('READ_CONTRACT_INVALID');
  });
  it('all open obligations carry recovery; all satisfied ones carry canonical proofs', () => {
    for (const d of projections(preparePlannerM3Frame(input()))) {
      if (d.state === 'SATISFIED')
        expect(d.satisfaction!.proofReferences.length).toBeGreaterThan(0);
      else expect(d.recovery.length).toBeGreaterThan(0);
      expect(d.executionAuthorized).toBe(false);
    }
  });
  it('transport is QA-pinned and exposes only bounded metadata calls', async () => {
    expect(() =>
      createPlannerM3LedgerAdapter({ projectId: 'production', select: vi.fn(), rpc: vi.fn() }),
    ).toThrow('QA_ONLY');
    const rpc = vi.fn(async (name: string) =>
      name === 'qa_planner_v2_m3_begin'
        ? { cursor: '', status: 'STAGING' }
        : name === 'qa_planner_v2_m3_step'
          ? { cursor: '0:key', status: 'SEALED' }
          : {},
    );
    const adapter = createPlannerM3LedgerAdapter({
      projectId: 'shfsjyjxmgwnlexmdkcs',
      select: vi.fn(),
      rpc,
    });
    await adapter.materialize('frame', preparePlannerM3Frame(input()), 1);
    expect(rpc.mock.calls.filter((c) => c[0] === 'qa_planner_v2_m3_step')).toHaveLength(1);
    expect(rpc.mock.calls.every((c) => c[0].startsWith('qa_planner_v2_m3_'))).toBe(true);
  });
});
