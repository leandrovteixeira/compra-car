import type { PlannerEntityRef } from './planner-v2';

export const FACT_CHANGE_VERSION = 'FACT_CHANGE_V1' as const;
export interface FactChange {
  readonly version: typeof FACT_CHANGE_VERSION;
  readonly eventId: string;
  readonly entity: PlannerEntityRef;
  readonly entityKey: string;
  readonly entityRevision: number;
  readonly previousFactVersion: string;
  readonly newFactVersion: string;
  readonly changedDimensions: readonly string[];
  readonly sourceTable: string;
  readonly sourceKey: string;
  readonly operation: 'INSERT' | 'UPDATE' | 'DELETE' | 'ACTIVATE';
  readonly previousScope: unknown;
  readonly currentScope: unknown;
  readonly transactionId: string;
  readonly correlationId: string;
  readonly actorRef: string | null;
  readonly origin: string;
  readonly occurredAt: string;
}
/** Stable UTF-8 schema-key JSON shared with the PostgreSQL receipt verifier. No observation clock. */
export function plannerCanonicalJson(value: unknown): string {
  if (Array.isArray(value)) return '[' + value.map(plannerCanonicalJson).join(',') + ']';
  if (value !== null && typeof value === 'object')
    return (
      '{' +
      Object.entries(value)
        .filter(([, v]) => v !== undefined)
        .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
        .map(([k, v]) => JSON.stringify(k) + ':' + plannerCanonicalJson(v))
        .join(',') +
      '}'
    );
  const encoded = JSON.stringify(value);
  if (encoded === undefined) throw new Error('PLANNER_V2_NON_JSON_VALUE');
  return encoded;
}
