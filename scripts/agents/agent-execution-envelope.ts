import type { AgentBudgetJob } from './agent-pilot-budget';

// Standard long-context rates, including the higher documented cache-write
// rate. The full model context bounds input even if local tokenization drifts.
export const compactPriceEnvelope = {
  model: 'gpt-5.6-luna',
  calls: 1,
  retries: 0,
  inputTokens: 1_050_000,
  outputTokens: 1_100,
  externalOperations: 0,
  maximumUsd: (1_050_000 * 1 + 1_100 * 2.4) / 1_000_000,
} as const;

export function requireCalibratedReservation(job: AgentBudgetJob, individualLimit: number): number {
  const envelope = job.job_type === 'PRICE_INTELLIGENCE' && job.input?.provider === 'compact-match'
    ? compactPriceEnvelope : undefined;
  if (!envelope || envelope.maximumUsd > individualLimit || envelope.maximumUsd > 1)
    throw new Error('COST_EXECUTION_ENVELOPE_UNPROVEN');
  return envelope.maximumUsd;
}
