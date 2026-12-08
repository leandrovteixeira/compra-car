import type { PaidAgentKind } from './agent-pilot-budget';

/** Input contract for the future planner. No dispatcher consumes it yet. */
export type AgentWorkPlan = Readonly<{
  market: 'BR';
  brand: string;
  agent: PaidAgentKind | 'FIPE_DISCOVERY';
  target?: Readonly<{ mmvId: string; model: string; version: string; modelYear?: number }>;
  priority: 'P0' | 'P1' | 'P2' | 'P3';
  dependsOnJobIds: readonly string[];
  evidenceVersion: string;
  idempotencyKey: string;
  estimatedUsd: number | null;
  maximumExposureUsd: number;
  maxInputTokens: number;
  maxOutputTokens: number;
  state: 'READY' | 'WAITING_REVIEW' | 'BLOCKED';
  blockedReason?: string;
}>;
