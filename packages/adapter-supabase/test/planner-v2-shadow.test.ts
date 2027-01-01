import { readFileSync } from 'node:fs';
import { describe, expect, it, vi } from 'vitest';
import { planPlannerV2, plannerEntityKey } from '@compra-car/core/planner-v2';
import {
  createPlannerV2ShadowReader,
  normalizePlannerV2Snapshot,
  PLANNER_V2_SHADOW_SELECT,
  PLANNER_V2_QA_PROJECT,
} from '../src/planner-v2-shadow-reader';
import { comparePlannerV2Shadow } from '../src/planner-v2-shadow';

const raw = JSON.parse(
  readFileSync(
    new URL('../../../docs/agents/receipts/planner-v2-m1-readonly-qa.json', import.meta.url),
    'utf8',
  ),
);
const read = () => normalizePlannerV2Snapshot(structuredClone(raw));

describe('Planner V2 QA read adapters and shadow comparison', () => {
  it('detects semantic fact edits at stable row IDs without turning them into new paid evidence', () => {
    const base = read(),
      copy = structuredClone(raw),
      f = copy.fipe[0];
    f.fipe_code = 'changed-confirmed-code';
    const after = normalizePlannerV2Snapshot(copy);
    const beforeTarget = base.targets.find(
      (t) => t.entity.kind === 'MMV' && t.entity.id === f.mmv_id && t.goal === 'FIPE',
    )!;
    const afterTarget = after.targets.find(
      (t) => t.entity.kind === 'MMV' && t.entity.id === f.mmv_id && t.goal === 'FIPE',
    )!;
    expect(afterTarget.factsRevision).not.toBe(beforeTarget.factsRevision);
    expect(afterTarget.evidenceRevision).toBe(beforeTarget.evidenceRevision);
    const price = copy.prices.find((p: { is_current: boolean }) => p.is_current);
    price.value_revision = 'changed-value-or-commercial-terms';
    const changed = normalizePlannerV2Snapshot(copy);
    const priceTarget = (s: typeof base) =>
      s.targets.find(
        (t) =>
          t.entity.kind === 'PRODUCT' &&
          t.entity.id === String(price.product_id) &&
          t.goal === 'PRICE',
      )!;
    expect(priceTarget(changed).factsRevision).not.toBe(priceTarget(base).factsRevision);
  });
  it('computes V2 obligations from facts instead of mirroring V1 cached statuses', () => {
    const before = read(),
      copy = structuredClone(raw);
    for (const row of copy.v1Products)
      for (const stage of Object.values(row.stages) as { state: string; reason: string }[]) {
        stage.state = 'RESOLVED';
        stage.reason = 'FORCED_LEGACY_CACHE';
      }
    for (const row of copy.v1Models) row.status = 'COMPLETED';
    const after = normalizePlannerV2Snapshot(copy);
    expect(planPlannerV2(after.targets, after.capturedAt)).toEqual(
      planPlannerV2(before.targets, before.capturedAt),
    );
  });
  it('covers the 52 private/public products and all six first-class scopes', () => {
    const s = read();
    const products = s.targets.filter((t) => t.entity.kind === 'PRODUCT');
    expect(new Set(products.map((t) => t.entity.id)).size).toBe(52);
    expect(new Set(s.targets.map((t) => t.entity.kind))).toEqual(
      new Set(['BRAND', 'MM', 'MMV', 'MMV_MY', 'PRODUCT', 'SOURCE_OPPORTUNITY']),
    );
    expect(new Set(s.targets.map((t) => t.entity.brand))).toEqual(
      new Set(['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN']),
    );
    expect(raw.products.some((p: { is_public: boolean }) => !p.is_public)).toBe(true);
  });
  it('normalizes VW consistently with existing immutable brand key semantics', () => {
    const s = read();
    expect(raw.products.filter((p: { brand: string }) => p.brand === 'VW')).toHaveLength(16);
    expect(
      new Set(
        s.targets
          .filter((t) => t.entity.kind === 'PRODUCT' && t.entity.brand === 'VOLKSWAGEN')
          .map((t) => t.entity.id),
      ).size,
    ).toBe(16);
  });
  it('uses exact canonical associations, keeps multiple MY scopes and no product stubs', () => {
    const s = read();
    const modelWithoutMmv = raw.models.find(
      (m: { id: string }) => !raw.mmvs.some((v: { model_id: string }) => v.model_id === m.id),
    );
    expect(modelWithoutMmv).toBeDefined();
    const mmvWithoutProduct = raw.mmvs.filter(
      (v: { id: string }) => !raw.products.some((p: { mmv_id: string }) => p.mmv_id === v.id),
    );
    expect(mmvWithoutProduct).toHaveLength(5);
    for (const m of mmvWithoutProduct) {
      const decisions = planPlannerV2(s.targets, s.capturedAt).filter(
        (d) => d.entity.kind === 'MMV' && d.entity.id === m.id,
      );
      expect(decisions.map((d) => d.goal)).toContain('PRICE_RESEARCH');
      expect(decisions.map((d) => d.goal)).toContain('SPEC_RESEARCH');
      expect(decisions.every((d) => d.isObligation)).toBe(true);
    }
    const copy = structuredClone(raw),
      first = copy.years[0];
    copy.years.push({ ...first, id: 'additional-year', model_year: 2030 });
    const years = normalizePlannerV2Snapshot(copy).targets.filter(
      (t) => t.entity.kind === 'MMV_MY' && t.entity.id.startsWith(first.mmv_id + ':'),
    );
    expect(new Set(years.map((t) => t.entity.id)).size).toBeGreaterThanOrEqual(2);
    const added = years.filter((t) => t.entity.id.endsWith(':2030'));
    expect(added.every((t) => t.coverage.proofs.length === 0)).toBe(true);
    expect(
      new Set(s.targets.filter((t) => t.entity.kind === 'PRODUCT').map((t) => t.entity.id)),
    ).toEqual(new Set(raw.products.map((p: { id: number }) => String(p.id))));
  });
  it('keeps source/schedule/lease/semantic gaps explicit instead of inventing permission', () => {
    const s = read(),
      report = comparePlannerV2Shadow(s);
    expect(
      report.rows.every(
        (r) => r.decision.executionAuthorized === false && r.decision.persisted === false,
      ),
    ).toBe(true);
    expect(
      report.rows
        .filter((r) => r.decision.workRequired)
        .every((r) => r.decision.recovery.length > 0),
    ).toBe(true);
    expect(
      s.targets.every(
        (t) => t.policy.schedule === 'UNKNOWN' && t.sourceAvailable === null && t.review === null,
      ),
    ).toBe(true);
    expect(s.targets.every((t) => t.evidenceRevision === 'UNMAPPED')).toBe(true);
    expect(s.targets.every((t) => t.attempts.every((a) => a.leaseValidUntil === null))).toBe(true);
  });
  it('deduplicates canonical obligations while retaining all product projections', () => {
    const s = read(),
      d = planPlannerV2(s.targets, s.capturedAt);
    const obligations = d.filter((x) => x.isObligation);
    expect(new Set(obligations.map((x) => x.goalKey)).size).toBe(obligations.length);
    expect(d.every((x) => obligations.some((o) => o.goalKey === x.goalKey))).toBe(true);
    expect(
      d.filter((x) => x.entity.kind === 'PRODUCT' && !x.goal.includes('RESEARCH')),
    ).toHaveLength(312);
  });
  it('does not let published-but-expired prices or partial Spec become satisfied', () => {
    const s = read(),
      d = planPlannerV2(s.targets, s.capturedAt);
    expect(d.filter((x) => x.goal === 'SPEC').every((x) => x.state !== 'SATISFIED')).toBe(true);
    const copy = structuredClone(raw);
    const p = copy.prices.find((x: { is_current: boolean }) => x.is_current);
    p.ends_on = '2026-12-29';
    const after = normalizePlannerV2Snapshot(copy);
    const price = planPlannerV2(after.targets, after.capturedAt).find(
      (x) =>
        x.entity.kind === 'PRODUCT' && x.entity.id === String(p.product_id) && x.goal === 'PRICE',
    );
    expect(price?.workRequired).toBe(true);
    expect(price?.coverage.state).toBe('STALE');
  });
  it('ends a current proof at a known next price period even when ends_on is null', () => {
    const copy = structuredClone(raw),
      p = copy.prices.find((x: { is_current: boolean }) => x.is_current);
    p.ends_on = null;
    p.next_starts_on = '2027-01-01';
    const s = normalizePlannerV2Snapshot(copy);
    const d = planPlannerV2(s.targets, '2027-01-01T03:00:00Z').find(
      (d) =>
        d.entity.kind === 'PRODUCT' && d.entity.id === String(p.product_id) && d.goal === 'PRICE',
    );
    expect(d?.coverage.state).toBe('STALE');
    expect(d?.satisfaction).toBeNull();
  });
  it('rejects snapshots from another project and malformed policy/arrays', async () => {
    expect(() => normalizePlannerV2Snapshot({ ...raw, projectId: 'production' })).toThrow(
      'QA_ONLY',
    );
    expect(() => createPlannerV2ShadowReader({ projectId: 'production', select: vi.fn() })).toThrow(
      'QA_ONLY',
    );
    expect(() => normalizePlannerV2Snapshot({ ...raw, models: null })).toThrow(
      'INVALID_READ_ARRAY',
    );
    expect(() =>
      normalizePlannerV2Snapshot({ ...raw, policy: { ...raw.policy, paused: null } }),
    ).toThrow('INVALID_POLICY');
  });
  it('invokes only one static SELECT through the injected connector, no operational RPC', async () => {
    const select = vi.fn().mockResolvedValue(structuredClone(raw)),
      rpc = vi.fn();
    const transport = { projectId: PLANNER_V2_QA_PROJECT, select, rpc };
    await createPlannerV2ShadowReader(transport).readSnapshot();
    expect(select).toHaveBeenCalledExactlyOnceWith(PLANNER_V2_SHADOW_SELECT);
    expect(rpc).not.toHaveBeenCalled();
    expect(PLANNER_V2_SHADOW_SELECT).not.toMatch(
      /\b(?:insert|update|delete|truncate|alter|create|drop|grant|call|set_config|pg_advisory_lock)\b/iu,
    );
    expect(PLANNER_V2_SHADOW_SELECT).not.toMatch(
      /qa_\w*(?:claim|tick|reserve|preflight|reconcile)\s*\(/iu,
    );
  });
  it('replays deterministically under row order changes without altering financial inputs', () => {
    const copy = structuredClone(raw);
    copy.models.reverse();
    copy.mmvs.reverse();
    copy.products.reverse();
    copy.years.reverse();
    copy.fipe.reverse();
    copy.jobs.reverse();
    const a = comparePlannerV2Shadow(read()),
      b = comparePlannerV2Shadow(normalizePlannerV2Snapshot(copy));
    expect(b).toEqual(a);
    expect(raw.controls.unknown).toBe(16);
  });
  it('reports V2 contract ambiguity instead of selecting one legacy observation', () => {
    const s = read(),
      original = s.v1[0];
    const report = comparePlannerV2Shadow({
      ...s,
      v1: [...s.v1, { ...original, state: 'CONFLICT' }],
    });
    expect(report.rows.some((r) => r.classification === 'V2_CONTRACT_ISSUE')).toBe(true);
  });
  it('justifies a V1 partial-Spec completeness defect without treating every missing row as a defect', () => {
    const s = read();
    const t = s.targets.find(
      (t) => t.entity.kind === 'PRODUCT' && t.goal === 'SPEC' && t.coverage.state === 'PARTIAL',
    )!;
    const v1 = {
      entityKey: plannerEntityKey(t.entity),
      goal: 'SPEC',
      state: 'RESOLVED',
      reason: 'LEGACY_CONFIRMED',
      checkedAt: s.capturedAt,
      source: 'test-only',
    };
    const r = comparePlannerV2Shadow({ ...s, v1: [v1] });
    expect(
      r.rows.find((r) => r.decision.entity.id === t.entity.id && r.decision.goal === 'SPEC')
        ?.classification,
    ).toBe('V1_DEFECT');
    expect(r.rows.some((r) => r.classification === 'OBSERVATION_LIMITATION')).toBe(true);
  });
});
