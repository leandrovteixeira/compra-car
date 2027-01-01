import type { LegacySupabaseClient } from './client';

export interface PlannerV2WorkerIdentity {
  readonly boot: string;
  readonly commit: string;
}
/** Prepared transport only. No runtime imports this entry in M4.2A. */
export class PlannerV2ReadinessAdapter {
  constructor(private readonly db: LegacySupabaseClient) {}

  private async call(
    name: string,
    args: Record<string, unknown>,
  ): Promise<Record<string, unknown>> {
    const { data, error } = await this.db.rpc(name, args);
    if (error) {
      // Preserve enumerated contract errors, never raw database/provider messages.
      const code = /^(?:M42A|V2)_[A-Z0-9_]{3,100}$/u.test(error.message)
        ? error.message
        : 'V2_RPC_FAILED';
      throw Error(code);
    }
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw Error('V2_RECEIPT_INVALID');
    return data as Record<string, unknown>;
  }

  prepare(obligation: string, revision: number) {
    return this.call('qa_planner_v2_prepare_job', { p_id: obligation, p_revision: revision });
  }
  materialize(obligation: string, revision: number) {
    return this.call('qa_planner_v2_materialize', { p_id: obligation, p_revision: revision });
  }
  async ready(): Promise<readonly { id: string; revision: number }[]> {
    const receipt = await this.call('qa_planner_v2_next_ready', {});
    if (!Array.isArray(receipt.targets) || receipt.targets.length > 1)
      throw Error('V2_READY_RECEIPT_INVALID');
    return receipt.targets as { id: string; revision: number }[];
  }
  claim(worker: PlannerV2WorkerIdentity) {
    return this.call('qa_planner_v2_claim', { p_boot: worker.boot, p_commit: worker.commit });
  }
  register(worker: PlannerV2WorkerIdentity, watcher: boolean) {
    return this.call('qa_planner_v2_register_worker_m44', {
      p_boot: worker.boot,
      p_commit: worker.commit,
      p_watcher: watcher,
      p_contract: 'PLANNER_EXECUTOR_M42A4_V1',
    });
  }
  finishRun(job: string, token: string, worker: PlannerV2WorkerIdentity, run: string) {
    return this.call('qa_planner_v2_finish_run', {
      p_job: job,
      p_token: token,
      p_boot: worker.boot,
      p_commit: worker.commit,
      p_run: run,
    });
  }
  renew(job: string, token: string, worker: PlannerV2WorkerIdentity) {
    return this.call('qa_planner_v2_lease', {
      p_job: job,
      p_token: token,
      p_boot: worker.boot,
      p_commit: worker.commit,
    });
  }
  finish(job: string, token: string, worker: PlannerV2WorkerIdentity) {
    return this.call('qa_planner_v2_finish', {
      p_job: job,
      p_token: token,
      p_boot: worker.boot,
      p_commit: worker.commit,
    });
  }
  recover(job: string) {
    return this.call('qa_planner_v2_recover', { p_job: job });
  }
}
