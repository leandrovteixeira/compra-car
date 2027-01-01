import { readFileSync } from 'node:fs';
import { describe, it, expect } from 'vitest';
import { planPlannerV2 } from '@compra-car/core/planner-v2';
import { normalizePlannerV2M41, PLANNER_V2_M41_SELECT } from '../src/planner-v2-m41-compatibility';
import { normalizePlannerV2M2 } from '../src/planner-v2-m2-compatibility';
const raw = JSON.parse(
  readFileSync(
    new URL('../../../docs/agents/receipts/planner-v2-m2-compatible-qa.json', import.meta.url),
    'utf8',
  ),
);
function fixture(live: boolean) {
  const x = structuredClone(raw);
  x.context.workers = x.context.workers.map((w: Record<string, unknown>) => ({
    ...w,
    live,
    capabilities: [...(w.capabilities as string[]), 'ENTITY_SOURCE_RESEARCH_V1'],
  }));
  x.m41 = {
    version: 'PLANNER_V2_M41_READ_V1',
    authority: { authority: 'V1', epoch: 1, revision: 1 },
    certificates: x.context.attempts
      .filter((a: Record<string, unknown>) => a.paid_send_recorded && a.product_id)
      .map((a: Record<string, unknown>) => ({
        job_id: a.id,
        product_id: String(a.product_id),
        evidence_revision: a.evidence_revision,
        request_hash: 'verified-historical-hash',
        reservation_id: 'historical-reservation',
        contract: 'TERMINAL_PAID_NO_REPLAY_V1',
        satisfies_coverage: false,
        authorizes_execution: false,
      })),
  };
  return x;
}
describe('M4.1 compatibility', () => {
  it('keeps the current shared read boundary bound to the M4.1 adapter', () => {
    const sql = readFileSync(
      new URL(
        '../../../supabase/migrations/20261231193349_qa_planner_v2_m41_shadow_read_contract.sql',
        import.meta.url,
      ),
      'utf8',
    );
    expect(sql).toContain(PLANNER_V2_M41_SELECT);
    expect(sql).toContain("'{entityResearch,kind}'='MMV'");
  });
  it('covers every previously unsupported scope only with a live advertised executor', () => {
    const compatible = normalizePlannerV2M41(fixture(true));
    const decisions = planPlannerV2(compatible.snapshot.targets, compatible.snapshot.capturedAt);
    const baseline = normalizePlannerV2M2(raw);
    const missing = new Set(
      planPlannerV2(baseline.snapshot.targets, baseline.snapshot.capturedAt)
        .filter(
          (d) =>
            d.state === 'WAITING_CAPABILITY' &&
            d.blockers.some((b) => b.code === 'EXECUTOR_SCOPE_UNSUPPORTED'),
        )
        .map((d) => d.projectionKey),
    );
    expect(missing.size).toBe(167);
    expect(
      decisions.filter(
        (d) =>
          missing.has(d.projectionKey) &&
          d.blockers.some((b) => b.code === 'EXECUTOR_SCOPE_UNSUPPORTED'),
      ),
    ).toHaveLength(0);
    expect(
      compatible.snapshot.targets.some(
        (t) =>
          t.entity.kind === 'MM' &&
          t.capabilities.some(
            (c) =>
              c.id === 'ENTITY_SOURCE_RESEARCH' && !c.requiresProduct && !c.requiresCanonicalMy,
          ),
      ),
    ).toBe(true);
    expect(normalizePlannerV2M41(fixture(false)).m41.researchReady).toBe(false);
  });
  it('certifies terminal receipts as a no-replay hold, never new evidence or satisfaction', () => {
    const compatible = normalizePlannerV2M41(fixture(true));
    const held = compatible.snapshot.targets.filter((t) =>
      t.compatibilityBlockers?.some((b) => b.code === 'LEGACY_PAID_NO_REPLAY'),
    );
    expect(held.length).toBeGreaterThan(0);
    for (const target of held) {
      expect(
        target.compatibilityBlockers?.find((b) => b.code === 'LEGACY_PAID_NO_REPLAY')?.state,
      ).toBe('WAITING_EVIDENCE');
      expect(target.evidenceRevision).toBe('UNMAPPED');
    }
    const invalid = fixture(true);
    invalid.m41.certificates[0].authorizes_execution = true;
    expect(
      normalizePlannerV2M41(invalid).snapshot.targets.some((t) =>
        t.compatibilityBlockers?.some((b) => b.code === 'EVIDENCE_SCOPE_MAPPING_REQUIRED'),
      ),
    ).toBe(true);
  });
  it('rejects operational V2 state in M4.1', () => {
    const x = fixture(true);
    x.m41.authority.authority = 'V2';
    expect(() => normalizePlannerV2M41(x)).toThrow('AUTHORITY_INVALID');
  });
  it('reads explicit V2 and rollback epochs only under the versioned metadata contract', () => {
    for (const authority of [
      { authority: 'V2', epoch: 3, revision: 3 },
      { authority: 'V1', epoch: 5, revision: 5 },
    ]) {
      const x = fixture(true);
      x.m41.version = 'PLANNER_V2_M43_READ_V1';
      x.m41.authority = authority;
      const normalized = normalizePlannerV2M41(x);
      expect(normalized.m41.authority).toEqual(authority);
      expect(
        planPlannerV2(normalized.snapshot.targets, normalized.snapshot.capturedAt).every(
          (d) => d.executionAuthorized === false,
        ),
      ).toBe(true);
    }
    const x = fixture(true);
    x.m41.version = 'PLANNER_V2_M43_READ_V1';
    x.m41.authority.epoch = 0;
    expect(() => normalizePlannerV2M41(x)).toThrow('M41_AUTHORITY_INVALID');
  });
});
