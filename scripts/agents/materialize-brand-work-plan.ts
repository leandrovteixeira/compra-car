import type { BrandPlannerDispatchRequest } from '@compra-car/adapter-supabase';

import { compareWorkPlans, planBrandWork, type PlannerSnapshot } from './agent-work-plan';

type Dispatcher = {
  materializeWork(input: BrandPlannerDispatchRequest): Promise<unknown>;
};

export async function dispatchBrandWorkPlan(
  snapshot: PlannerSnapshot,
  dispatcher: Dispatcher,
  actorId: string,
  options: { simulate?: boolean } = {},
) {
  const plan = planBrandWork(snapshot);
  const maxBatchSize = snapshot.policy.profiles.brandPlanner.maxBatchSize;
  if (
    maxBatchSize === undefined ||
    !Number.isInteger(maxBatchSize) ||
    maxBatchSize < 1 ||
    maxBatchSize > 20
  ) {
    throw new Error('PLANNER_BATCH_INVALID');
  }
  const results = [];
  // Run one bounded batch per pass. The caller refreshes observations after completion.
  const candidates = plan.brands
    .flatMap(({ jobs }) => jobs)
    .filter(
      (job) =>
        job.state === 'READY' && (!job.requiresPaidReservation || job.capacityPreview === 'FITS'),
    )
    .sort(compareWorkPlans)
    .slice(0, maxBatchSize);
  if (candidates.length) {
    results.push(
      await dispatcher.materializeWork({
        actorId,
        expectedRevision: plan.policyRevision,
        proposals: candidates,
        simulate:
          options.simulate !== false ||
          !['SUPERVISED', 'AUTONOMOUS'].includes(snapshot.policy.mode) ||
          snapshot.policy.paused,
      }),
    );
  }
  return { plan, results };
}
