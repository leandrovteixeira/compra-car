import type { PlannerDecision, PlannerTarget } from '@compra-car/core/planner-v2';
import type { FactChange } from '@compra-car/core/planner-v2-events';
export type PlannerV2LedgerDecision =
  | PlannerDecision
  | (Omit<PlannerDecision, 'version' | 'goal'> & {
      readonly version: 'PLANNER_V2_M3_COMPATIBILITY_V1';
      readonly goal:
        | 'RECONCILE_FINANCIAL_EXPOSURE'
        | 'ASSOCIATE_REVIEW'
        | 'RECOVER_LEGACY_HANDOFF'
        | 'ADOPT_EXISTING_EXECUTION';
    });
export interface PlannerV2LedgerItem {
  readonly key: string;
  readonly kind: 'PROJECTION' | 'HISTORY';
  readonly data: Readonly<Record<string, unknown>>;
}
export interface PlannerV2LedgerMetadata {
  readonly version: 'PLANNER_V2_M3_FRAME_V1';
  readonly mode: 'SHADOW';
  readonly authority: 'V1' | 'V2';
  readonly epoch?: number;
  readonly executionAuthorized: false;
  readonly capturedAt: string;
  readonly policyVersion: number;
  readonly policyHash: string;
  readonly count: number;
  readonly digest: string;
  readonly frontier: readonly unknown[];
}
export type { FactChange } from '@compra-car/core/planner-v2-events';

export interface PlannerV2EventPort {
  pending(consumerId: string, limit: number): Promise<readonly FactChange[]>;
  readCompatibleSnapshot(events?: readonly FactChange[]): Promise<PlannerV2Snapshot>;
  acknowledge(
    consumerId: string,
    event: FactChange,
    receipt: PlannerV2ConsumptionReceipt,
  ): Promise<unknown>;
}
export interface PlannerV2ConsumptionReceipt {
  readonly version: 'PLANNER_V2_SHADOW_CONSUMPTION_V1';
  readonly mode: 'SHADOW';
  readonly authority: 'V1';
  readonly executionAuthorized: false;
  readonly eventId: string;
  readonly entityRevision: number;
  readonly snapshotAt: string;
  readonly policyVersion: number;
  readonly decisionCount: number;
  readonly decisionDigest: string;
  readonly states: Readonly<Record<string, number>>;
  readonly disposition: 'REASSESSED' | 'OUT_OF_SCOPE_TRACKED';
  readonly recovery: string;
}

export interface PlannerV2Snapshot {
  readonly version: 'PLANNER_V2_SNAPSHOT_V1';
  readonly environment: 'QA';
  readonly projectId: 'shfsjyjxmgwnlexmdkcs';
  readonly capturedAt: string;
  readonly policyVersion: number;
  readonly policyHash: string;
  readonly targets: readonly PlannerTarget[];
  readonly v1: readonly PlannerV1Observation[];
  readonly limitations: readonly string[];
  readonly deferredEventIds?: readonly string[];
}
/** Observation of stored V1 state; this is not an invocation or simulation of V1 RPCs. */
export interface PlannerV1Observation {
  readonly entityKey: string;
  readonly goal: string;
  readonly state: string;
  readonly reason: string;
  readonly checkedAt: string | null;
  readonly source: string;
}
export interface PlannerV2ReadPort {
  readSnapshot(): Promise<PlannerV2Snapshot>;
}
export type PlannerShadowClassification =
  | 'AGREEMENT'
  | 'V1_DEFECT'
  | 'CAPABILITY_LIMITATION'
  | 'V2_CONTRACT_ISSUE'
  | 'OBSERVATION_LIMITATION';
export interface PlannerShadowRow {
  readonly decision: PlannerDecision;
  readonly v1: PlannerV1Observation | null;
  readonly classification: PlannerShadowClassification;
  readonly explanation: string;
}
export interface PlannerV2ShadowReport {
  readonly version: 'PLANNER_V2_SHADOW_V1';
  readonly capturedAt: string;
  readonly authority: 'V1';
  readonly executionAuthorized: false;
  readonly policyVersion: number;
  readonly rows: readonly PlannerShadowRow[];
  readonly counts: Readonly<Record<string, number>>;
  readonly limitations: readonly string[];
}
