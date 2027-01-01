import { readFileSync } from 'node:fs';
import { describe, it, expect, vi } from 'vitest';
import { createHash } from 'node:crypto';
import { planPlannerV2 } from '@compra-car/core/planner-v2';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';
import {
  normalizePlannerV2M2,
  plannerM2SelectForReviews,
} from '../src/planner-v2-m2-compatibility';
import { normalizePlannerV2Snapshot } from '../src/planner-v2-shadow-reader';
import {
  createPlannerV2EventAdapter,
  consumePlannerV2Shadow,
  normalizeFactChanges,
} from '../src/planner-v2-events-adapter';
const raw = JSON.parse(
  readFileSync(
    new URL('../../../docs/agents/receipts/planner-v2-m2-compatible-qa.json', import.meta.url),
    'utf8',
  ),
);
const events = JSON.parse(
  readFileSync(
    new URL('../../../docs/agents/receipts/planner-v2-m2-events-qa.json', import.meta.url),
    'utf8',
  ),
);
const copy = () => structuredClone(raw);
describe('M2 compatibility and durable shadow consumer', () => {
  it.each(['MY', 'FIPE'])(
    'exposes an executable %s decision before product/MY application',
    (goal) => {
      const data = copy();
      const target = normalizePlannerV2M2(data).snapshot.targets.find(
        (t) => t.goal === goal && t.entity.kind === 'MMV',
      );
      expect(target).toBeDefined();
      data.context.reviews = [
        {
          entity_kind: 'FINDING',
          entity_id: events[0].event_id,
          product_id: null,
          mmv_id: target!.entity.id,
          model_year: null,
          contract: {
            revision: 'ACTIONABLE_REVIEW_V1',
            status: 'READY',
            agent: goal === 'MY' ? 'PRODUCT_YEAR' : 'FIPE_DISCOVERY',
            actions: ['ACCEPT', 'REJECT'],
          },
        },
      ];
      const result = normalizePlannerV2M2(data).snapshot.targets.find(
        (t) => t.goal === goal && t.entity.id === target!.entity.id,
      )!;
      expect(result.review?.executable).toBe(true);
      expect(
        result.capabilities.some(
          (c) =>
            c.id === 'EXISTING_DOMAIN_REVIEW' &&
            c.available &&
            !c.requiresProduct &&
            !c.requiresCanonicalMy,
        ),
      ).toBe(true);
      data.context.reviews[0].contract.actions = ['REJECT'];
      expect(
        normalizePlannerV2M2(data).snapshot.targets.find(
          (t) => t.goal === goal && t.entity.id === target!.entity.id,
        )?.review,
      ).toBeNull();
      data.context.reviews[0].contract.actions = ['ACCEPT'];
      data.context.reviews[0].contract.revision = 'UNVERSIONED';
      expect(
        normalizePlannerV2M2(data).snapshot.targets.find(
          (t) => t.goal === goal && t.entity.id === target!.entity.id,
        )?.review,
      ).toBeNull();
    },
  );
  it('bounds targeted review reads and rejects identifiers that could alter SQL', () => {
    expect(() => plannerM2SelectForReviews([{ kind: 'FINDING', id: "x');select 1;--" }])).toThrow(
      'REVIEW_SCOPE_INVALID',
    );
    expect(() =>
      plannerM2SelectForReviews(
        Array.from({ length: 5 }, () => ({ kind: 'FINDING', id: events[0].event_id })),
      ),
    ).toThrow('REVIEW_SCOPE_INVALID');
  });
  it('leaves events beyond the bounded verification scope pending for the next batch', async () => {
    const source = events.map((e: Record<string, unknown>) => ({
      ...e,
      source_table: 'agent_findings',
      source_key: JSON.stringify({ id: e.event_id }),
    }));
    const rpc = vi.fn(async (name: string) =>
      name === 'qa_planner_v2_pending' ? source : { status: 'CONSUMED' },
    );
    const port = createPlannerV2EventAdapter({
      projectId: 'shfsjyjxmgwnlexmdkcs',
      select: async () => copy(),
      rpc,
    });
    const receipts = await consumePlannerV2Shadow(port, 'bounded', 100);
    expect(receipts).toHaveLength(4);
    expect(rpc.mock.calls.filter((c) => c[0] === 'qa_planner_v2_ack')).toHaveLength(4);
  });
  it('classifies all 420 baseline capability waits on the same MVCC facts', () => {
    const before = normalizePlannerV2Snapshot(raw.snapshot),
      after = normalizePlannerV2M2(copy()).snapshot;
    const old = planPlannerV2(before.targets, before.capturedAt),
      next = planPlannerV2(after.targets, after.capturedAt);
    expect(old.filter((d) => d.state === 'WAITING_CAPABILITY')).toHaveLength(420);
    expect(next.filter((d) => d.state === 'WAITING_CAPABILITY')).toHaveLength(174);
    expect(next).toHaveLength(old.length);
    expect(next.every((d) => !d.executionAuthorized && d.authority === 'V1')).toBe(true);
  });
  it('never mixes reviews and canonical facts from different snapshots or policies', () => {
    expect(() =>
      normalizePlannerV2M2({
        ...raw,
        context: { ...raw.context, capturedAt: '2027-01-01T00:00:00Z' },
      }),
    ).toThrow('SNAPSHOT_MISMATCH');
    expect(() =>
      normalizePlannerV2M2({ ...raw, context: { ...raw.context, policyVersion: 702 } }),
    ).toThrow('SNAPSHOT_MISMATCH');
  });
  it('retains six entity scopes and all five brands without constructing products', () => {
    const s = normalizePlannerV2M2(copy()).snapshot;
    expect(new Set(s.targets.map((t) => t.entity.kind)).size).toBe(6);
    expect(new Set(s.targets.map((t) => t.entity.brand)).size).toBe(5);
    expect(
      new Set(s.targets.filter((t) => t.entity.kind === 'PRODUCT').map((t) => t.entity.id)).size,
    ).toBe(52);
  });
  it('binds only one real existing product with a canonical MY for legacy research', () => {
    const r = normalizePlannerV2M2(copy());
    const bound = r.snapshot.targets.filter(
      (t) =>
        t.entity.kind === 'MMV' &&
        t.capabilities.some((c) => c.id === 'EXISTING_CANONICAL_PRODUCT_BRIDGE'),
    );
    expect(bound.length).toBeGreaterThan(0);
    for (const t of bound) {
      const products = raw.snapshot.products.filter(
        (p: { mmv_id: string; model_year: number }) =>
          p.mmv_id === t.entity.id &&
          raw.snapshot.years.some(
            (y: { mmv_id: string; model_year: number }) =>
              y.mmv_id === p.mmv_id && y.model_year === p.model_year,
          ),
      );
      expect(products).toHaveLength(1);
    }
    expect(r.classifications.some((c) => c.kind === 'EXECUTOR_SCOPE_MISSING')).toBe(true);
  });
  it('preserves Watcher autoRun OFF and reads effective schedule without inventing a window', () => {
    const r = copy();
    expect(r.context.watcherSchedule.autoRun).toBe(false);
    expect(r.context.watcherSchedule.frequency).toBe(4);
    for (const s of r.context.schedules) s.is_open = false;
    const targets = normalizePlannerV2M2(r).snapshot.targets;
    expect(targets.every((t) => t.policy.schedule === 'CLOSED')).toBe(true);
    expect(raw.context.watcherSchedule.autoRun).toBe(false);
  });
  it('does not interpret old worker heartbeats as current capabilities', () => {
    const r = copy();
    for (const w of r.context.workers) w.live = false;
    const s = normalizePlannerV2M2(r).snapshot;
    expect(
      s.targets.every((t) =>
        t.capabilities.filter((c) => c.id !== 'EXISTING_DOMAIN_REVIEW').every((c) => !c.available),
      ),
    ).toBe(true);
  });
  it('only exposes human actions from the existing live domain contract', () => {
    const s = normalizePlannerV2M2(copy()).snapshot;
    const actionable = s.targets.filter((t) => t.review?.executable);
    expect(actionable.length).toBeGreaterThan(0);
    expect(actionable.every((t) => t.review?.validatedFactsRevision === t.factsRevision)).toBe(
      true,
    );
    const d = planPlannerV2(s.targets, s.capturedAt);
    expect(d.filter((x) => x.goal === 'SPEC' && x.state === 'SATISFIED')).toHaveLength(0);
    expect(
      d.some(
        (x) =>
          x.goal === 'SPEC' && x.blockers.some((b) => b.code === 'VALIDATED_APPLICATION_REQUIRED'),
      ),
    ).toBe(true);
  });
  it('keeps paid scope ambiguity blocking instead of resetting dedupe', () => {
    const s = normalizePlannerV2M2(copy()).snapshot;
    const blocked = s.targets.filter((t) => t.attempts.some((a) => a.paidSendRecorded));
    expect(blocked.length).toBeGreaterThan(0);
    expect(
      blocked.every((t) =>
        t.compatibilityBlockers?.some((b) => b.code === 'EVIDENCE_SCOPE_MAPPING_REQUIRED'),
      ),
    ).toBe(true);
  });
  it('shares FIPE source cooldown across brands without creating financial admission', () => {
    const r = copy();
    r.context.sharedFipeCooldown = '2027-01-01T03:00:00Z';
    const s = normalizePlannerV2M2(r).snapshot;
    expect(
      s.targets
        .filter((t) => t.goal === 'FIPE')
        .every((t) =>
          t.compatibilityBlockers?.some((b) => b.code === 'SHARED_FIPE_SOURCE_COOLDOWN'),
        ),
    ).toBe(true);
  });
  it('rejects unknown event versions without acknowledging them', () => {
    expect(() => normalizeFactChanges([{ ...events[0], contract_version: 'FUTURE' }])).toThrow(
      'EVENT_CONTRACT_INVALID',
    );
  });
  it('reads events then facts, writes only metadata ACKs, and leaves failed work retryable', async () => {
    const order: string[] = [];
    const transport = {
      projectId: 'shfsjyjxmgwnlexmdkcs',
      select: vi.fn(async () => {
        order.push('facts');
        return copy();
      }),
      rpc: vi.fn(async (name: string) => {
        order.push(name);
        return name === 'qa_planner_v2_pending' ? events : { status: 'CONSUMED' };
      }),
    };
    const result = await consumePlannerV2Shadow(
      createPlannerV2EventAdapter(transport),
      'test',
      100,
    );
    expect(order[0]).toBe('qa_planner_v2_pending');
    expect(order[1]).toBe('facts');
    expect(result).toHaveLength(5);
    expect(new Set(order)).toEqual(
      new Set(['qa_planner_v2_pending', 'facts', 'qa_planner_v2_ack']),
    );
    const fail = {
      ...transport,
      select: vi.fn(async () => {
        throw Error('consumer crashed');
      }),
      rpc: vi.fn(async () => events),
    };
    await expect(
      consumePlannerV2Shadow(createPlannerV2EventAdapter(fail), 'test', 100),
    ).rejects.toThrow('crashed');
    expect(fail.rpc.mock.calls).toHaveLength(1);
  });
  it('preserves receipt idempotency and canonical digest independent of object property order', () => {
    expect(plannerCanonicalJson({ b: [2, 1], a: 'valor' })).toBe(
      plannerCanonicalJson({ a: 'valor', b: [2, 1] }),
    );
    expect(
      createHash('sha256')
        .update(plannerCanonicalJson({ authority: 'V1', mode: 'SHADOW' }))
        .digest('hex'),
    ).toHaveLength(64);
  });
  it('rejects another project before performing even a metadata read', () => {
    expect(() =>
      createPlannerV2EventAdapter({ projectId: 'production', select: vi.fn(), rpc: vi.fn() }),
    ).toThrow('QA_ONLY');
  });
});
