import { createHash } from 'node:crypto';
import type {
  FactChange,
  PlannerV2EventPort,
  PlannerV2ConsumptionReceipt,
} from '@compra-car/contracts';
import { planPlannerV2 } from '@compra-car/core/planner-v2';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';
import { normalizePlannerV2M2, plannerM2SelectForReviews } from './planner-v2-m2-compatibility';
import { PLANNER_V2_QA_PROJECT } from './planner-v2-shadow-reader';
import { assertLegacyServerRuntime } from './client';
type Row = Record<string, unknown>;
export function normalizeFactChanges(input: unknown): readonly FactChange[] {
  if (!Array.isArray(input)) throw new Error('PLANNER_V2_EVENTS_INVALID');
  return input.map((value: unknown) => {
    if (!value || typeof value !== 'object') throw new Error('PLANNER_V2_EVENT_INVALID');
    const r = value as Row,
      e = r.entity_ref as FactChange['entity'];
    if (
      r.contract_version !== 'FACT_CHANGE_V1' ||
      !e ||
      !['BRAND', 'MM', 'MMV', 'MMV_MY', 'PRODUCT', 'SOURCE_OPPORTUNITY'].includes(e.kind) ||
      !e.id ||
      !e.market ||
      !e.brand ||
      !Number.isSafeInteger(r.entity_revision) ||
      Number(r.entity_revision) < 1
    )
      throw new Error('PLANNER_V2_EVENT_CONTRACT_INVALID');
    return {
      version: 'FACT_CHANGE_V1',
      eventId: String(r.event_id),
      entity: e,
      entityKey: String(r.entity_key),
      entityRevision: Number(r.entity_revision),
      previousFactVersion: String(r.previous_fact_version),
      newFactVersion: String(r.new_fact_version),
      changedDimensions: Array.isArray(r.changed_dimensions)
        ? r.changed_dimensions.map(String)
        : String(r.changed_dimensions).replace(/[{}]/g, '').split(','),
      sourceTable: String(r.source_table),
      sourceKey: String(r.source_key),
      operation: r.operation as FactChange['operation'],
      previousScope: r.previous_scope,
      currentScope: r.current_scope,
      transactionId: String(r.transaction_id),
      correlationId: String(r.correlation_id),
      actorRef: r.actor_ref === null ? null : String(r.actor_ref),
      origin: String(r.origin),
      occurredAt: String(r.occurred_at),
    };
  });
}
export interface PlannerV2MetadataTransport {
  readonly projectId: string;
  readonly select: (sql: string) => Promise<unknown>;
  readonly rpc: (
    name: 'qa_planner_v2_pending' | 'qa_planner_v2_ack',
    args: Readonly<Record<string, unknown>>,
  ) => Promise<unknown>;
}
export function createPlannerV2EventAdapter(
  transport: PlannerV2MetadataTransport,
): PlannerV2EventPort {
  assertLegacyServerRuntime();
  if (transport.projectId !== PLANNER_V2_QA_PROJECT) throw new Error('PLANNER_V2_QA_ONLY');
  return {
    async pending(consumerId, limit) {
      return normalizeFactChanges(
        await transport.rpc('qa_planner_v2_pending', { p_consumer: consumerId, p_limit: limit }),
      );
    },
    async readCompatibleSnapshot(events = []) {
      const requested = events
        .map((event) => {
          let pk: Record<string, unknown> = {};
          try {
            pk = JSON.parse(event.sourceKey) as Record<string, unknown>;
          } catch {
            /* Activation keys need no review lookup. */
          }
          const scope = (event.currentScope ?? event.previousScope ?? {}) as Record<
            string,
            unknown
          >;
          if (event.sourceTable === 'agent_findings')
            return { eventId: event.eventId, kind: 'FINDING', id: String(pk.id) };
          if (event.sourceTable === 'agent_review_cases')
            return { eventId: event.eventId, kind: 'CASE', id: String(pk.id) };
          if (event.sourceTable === 'agent_fipe_mapping_candidates')
            return { eventId: event.eventId, kind: 'FIPE', id: String(pk.id) };
          if (scope.findingId || pk.finding_id)
            return {
              eventId: event.eventId,
              kind: 'FINDING',
              id: String(scope.findingId ?? pk.finding_id),
            };
          if (scope.reviewCaseId)
            return { eventId: event.eventId, kind: 'CASE', id: String(scope.reviewCaseId) };
          if (pk.entity_kind && pk.entity_id)
            return {
              eventId: event.eventId,
              kind: String(pk.entity_kind),
              id: String(pk.entity_id),
            };
          return null;
        })
        .filter((r): r is { eventId: string; kind: string; id: string } => r !== null);
      const unique = [
        ...new Map(
          requested.map((r) => [r.kind + ':' + r.id, { kind: r.kind, id: r.id }]),
        ).values(),
      ].slice(0, 4);
      const selected = new Set(unique.map((r) => r.kind + ':' + r.id));
      const snapshot = normalizePlannerV2M2(
        await transport.select(plannerM2SelectForReviews(unique)),
      ).snapshot;
      return {
        ...snapshot,
        deferredEventIds: requested
          .filter((r) => !selected.has(r.kind + ':' + r.id))
          .map((r) => r.eventId),
      };
    },
    async acknowledge(consumerId, event, receipt) {
      if (
        receipt.authority !== 'V1' ||
        receipt.executionAuthorized !== false ||
        receipt.mode !== 'SHADOW' ||
        receipt.eventId !== event.eventId ||
        receipt.entityRevision !== event.entityRevision
      )
        throw new Error('PLANNER_V2_ACK_CONTRACT_INVALID');
      return transport.rpc('qa_planner_v2_ack', {
        p_consumer: consumerId,
        p_event: event.eventId,
        p_engine: 'PLANNER_V2_M2',
        p_digest: createHash('sha256').update(plannerCanonicalJson(receipt)).digest('hex'),
        p_receipt: receipt,
      });
    },
  };
}
/** Read events BEFORE facts. Failed evaluation/ack leaves the immutable event pending; replay uses the same consumer ID. */
export async function consumePlannerV2Shadow(
  port: PlannerV2EventPort,
  consumerId: string,
  limit = 20,
) {
  const events = await port.pending(consumerId, limit);
  if (!events.length) return [];
  const snapshot = await port.readCompatibleSnapshot(events);
  const decisions = planPlannerV2(snapshot.targets, snapshot.capturedAt);
  const receipts: PlannerV2ConsumptionReceipt[] = [];
  for (const event of events) {
    if (snapshot.deferredEventIds?.includes(event.eventId)) continue;
    const affected = decisions.filter(
      (d) => event.entity.brand === '*' || d.entity.brand === event.entity.brand,
    );
    const states: Record<string, number> = {};
    for (const d of affected) states[d.state] = (states[d.state] ?? 0) + 1;
    const receipt: PlannerV2ConsumptionReceipt = {
      version: 'PLANNER_V2_SHADOW_CONSUMPTION_V1',
      mode: 'SHADOW',
      authority: 'V1',
      executionAuthorized: false,
      eventId: event.eventId,
      entityRevision: event.entityRevision,
      snapshotAt: snapshot.capturedAt,
      policyVersion: snapshot.policyVersion,
      decisionCount: affected.length,
      decisionDigest: createHash('sha256').update(plannerCanonicalJson(affected)).digest('hex'),
      states,
      disposition: affected.length ? 'REASSESSED' : 'OUT_OF_SCOPE_TRACKED',
      recovery: affected.length
        ? 'FOLLOW_RECORDED_DECISION_RECOVERY'
        : 'AUTHORIZED_SCOPE_CHANGE_OR_HISTORICAL_REPLAY',
    };
    await port.acknowledge(consumerId, event, receipt);
    receipts.push(receipt);
  }
  return receipts;
}
