import type { SupabaseClient } from '@supabase/supabase-js';
export class RuntimeSpecSupabaseAdapter {
  constructor(
    private readonly db: SupabaseClient,
    private readonly job: string,
    private readonly claimed: string,
  ) {}
  async context(): Promise<{ runId: string; brand: string }> {
    const { data, error } = await this.db.rpc('qa_runtime_spec_context', {
      p_job: this.job,
      p_claimed: this.claimed,
    });
    if (error || !data?.runId) throw Error('SPEC_RUNTIME_CONTEXT_FAILED');
    return data;
  }
  async finish(runId: string, receipt: unknown) {
    const { data, error } = await this.db.rpc('qa_runtime_spec_finish', {
      p_job: this.job,
      p_claimed: this.claimed,
      p_run: runId,
      p_receipt: receipt,
    });
    if (error)
      throw Error(
        'SPEC_RUNTIME_FINISH_FAILED sqlstate=' +
          (/^[A-Z0-9]{5}$/u.test(error.code ?? '') ? error.code : 'UNKNOWN'),
      );
    return data;
  }
  async checkpoint(runId: string, receipt: unknown) {
    const { error } = await this.db.rpc('qa_runtime_spec_checkpoint', {
      p_job: this.job,
      p_claimed: this.claimed,
      p_run: runId,
      p_receipt: receipt,
      p_failed: false,
    });
    if (error) throw Error('SPEC_RUNTIME_CHECKPOINT_FAILED');
  }
  async fail(runId: string, failure: unknown) {
    const { error } = await this.db.rpc('qa_runtime_spec_checkpoint', {
      p_job: this.job,
      p_claimed: this.claimed,
      p_run: runId,
      p_receipt: failure,
      p_failed: true,
    });
    if (error) throw Error('SPEC_RUNTIME_FAILURE_RECEIPT_FAILED');
  }
}
