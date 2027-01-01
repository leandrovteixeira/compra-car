import type {
  PlannerShadowRow,
  PlannerV2ShadowReport,
  PlannerV2Snapshot,
} from '@compra-car/contracts';
import { planPlannerV2, plannerEntityKey } from '@compra-car/core/planner-v2';

/** Comparison against stored observations only. An absent V1 row is not proof of a V1 defect. */
export function comparePlannerV2Shadow(snapshot: PlannerV2Snapshot): PlannerV2ShadowReport {
  const rows: PlannerShadowRow[] = planPlannerV2(snapshot.targets, snapshot.capturedAt).map(
    (decision) => {
      const matching = snapshot.v1.filter(
        (v) => v.entityKey === plannerEntityKey(decision.entity) && v.goal === decision.goal,
      );
      const v1 = matching[0] ?? null;
      let classification: PlannerShadowRow['classification'];
      let explanation: string;
      if (matching.length > 1) {
        classification = 'V2_CONTRACT_ISSUE';
        explanation = 'Multiple V1 mappings for one goal; comparison cannot select a winner.';
      } else if (v1?.state === 'CHECKPOINT_ONLY') {
        classification = 'OBSERVATION_LIMITATION';
        explanation =
          'V1 has a dependency checkpoint, but it does not establish a per-goal outcome or eligibility. Preserved as an observation, not reinterpreted as success.';
      } else if (!v1) {
        classification = 'OBSERVATION_LIMITATION';
        explanation =
          'No equivalent stored V1 observation. A missing product gap row does not demonstrate absence of all V1 producers.';
      } else if (v1.state === 'RESOLVED' && decision.workRequired) {
        classification =
          decision.coverage.state === 'PARTIAL' && decision.goal === 'SPEC'
            ? 'V1_DEFECT'
            : 'OBSERVATION_LIMITATION';
        explanation =
          classification === 'V1_DEFECT'
            ? 'V1 resolved the completeness goal with partial/unknown-denominator Spec; V2 keeps the completeness obligation open.'
            : 'Stored V1 resolution differs from current canonical proof. Check observation age before attributing a runtime defect.';
      } else if (decision.state === 'SATISFIED' && v1.state === 'RESOLVED') {
        classification = 'AGREEMENT';
        explanation = 'Both projections recognize an existing canonical coverage fact.';
      } else if (!decision.workRequired || decision.state === 'WAITING_HUMAN') {
        classification = 'OBSERVATION_LIMITATION';
        explanation =
          'A current proof/action differs from the stored observation; no mutating V1 re-evaluation was performed.';
      } else if (decision.blockers.some((b) => b.state === 'WAITING_CAPABILITY')) {
        classification = 'CAPABILITY_LIMITATION';
        explanation =
          'Work remains due, but a scope executor or pure source/schedule/evidence contract is missing; this is not execution authorization.';
      } else {
        classification = 'AGREEMENT';
        explanation =
          'Both keep coverage open. Different operational detail is retained rather than equating job completion with success.';
      }
      return { decision, v1, classification, explanation };
    },
  );
  const counts: Record<string, number> = {};
  for (const { decision, classification } of rows) {
    for (const key of [
      `classification:${classification}`,
      `scope:${decision.entity.kind}`,
      `state:${decision.state}`,
      `brand:${decision.entity.brand}`,
    ])
      counts[key] = (counts[key] ?? 0) + 1;
  }
  return {
    version: 'PLANNER_V2_SHADOW_V1',
    capturedAt: snapshot.capturedAt,
    authority: 'V1',
    executionAuthorized: false,
    policyVersion: snapshot.policyVersion,
    rows,
    counts,
    limitations: snapshot.limitations,
  };
}
