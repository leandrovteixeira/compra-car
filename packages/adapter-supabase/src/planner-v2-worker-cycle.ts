import type { PlannerAuthorityToken } from '@compra-car/core/planner-authority';
import { validatePlannerAuthorityToken } from '@compra-car/core/planner-authority';

export interface PlannerWorkerCyclePort {
  reconcile(): Promise<{ readonly complete: boolean }>;
  ready(): Promise<readonly { readonly id: string; readonly revision: number }[]>;
  materialize(id: string, revision: number): Promise<unknown>;
}

/** Drives the existing ledger; never computes eligibility or bypasses admission. */
export class PlannerV2WorkerCycle {
  private busy = false;
  private invalidated = true;
  constructor(
    private readonly token: PlannerAuthorityToken,
    private readonly port: PlannerWorkerCyclePort,
  ) {
    validatePlannerAuthorityToken(token);
  }

  /** Outcomes are facts too. A new reconciliation precedes any further admission. */
  invalidate(): void {
    this.invalidated = true;
  }

  async tick(): Promise<void> {
    if (this.token.authority === 'DRAINING') return;
    if (this.busy) return;
    this.busy = true;
    try {
      const frame = await this.port.reconcile();
      // V1 may reconcile metadata, but cannot even request operational materialization.
      if (this.token.authority !== 'V2' || !frame.complete) return;
      this.invalidated = false;
      const targets = await this.port.ready();
      if (targets.length > 1) throw Error('V2_ADMISSION_BATCH_BOUND_REQUIRED');
      for (const t of targets) {
        if (!/^[a-f0-9-]{36}$/iu.test(t.id) || !Number.isSafeInteger(t.revision) || t.revision < 1)
          throw Error('V2_READY_RECEIPT_INVALID');
        // SQL must recheck epoch, revision, facts, evidence, budget and concurrency atomically.
        if (this.invalidated) return;
        await this.port.materialize(t.id, t.revision);
        this.invalidated = true;
      }
    } finally {
      this.busy = false;
    }
  }
}
