import type { LegacySupabaseClient } from './client';
import { preparePlannerM3Frame, type PlannerM3Frame } from './planner-v2-m3-ledger';

type Row = Record<string, unknown>;
type Cycle = { id: string; token: string; phase: string; staged: number; frame?: PlannerM3Frame };
const phases = ['NEW', 'STAGING', 'APPLYING', 'CONSUMING', 'COMPLETE'];

/** One existing ledger engine, metadata only. Each tick executes at most one bounded step. */
export class PlannerContinuousShadow {
  private cycle: Cycle | undefined;
  private busy = false;
  private completed = false;
  get complete(): boolean {
    return this.completed;
  }
  constructor(
    private readonly db: LegacySupabaseClient,
    private readonly worker: { boot: string; commit: string },
    private readonly observe: (receipt: Row) => void = () => {},
  ) {}
  private async rpc(name: string, args: Row): Promise<Row> {
    const { data, error } = await this.db.rpc(name, args);
    if (error)
      throw Error(
        /^(SHADOW|M3|M41|M42A1|M43|M44)_[A-Z0-9_]{3,100}$/u.test(error.message)
          ? error.message
          : 'SHADOW_RPC_FAILED',
      );
    if (!data || typeof data !== 'object' || Array.isArray(data))
      throw Error('SHADOW_RECEIPT_INVALID');
    return data as Row;
  }
  async tick(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.completed = false;
    try {
      if (!this.cycle) {
        const r = await this.rpc('qa_planner_v2_shadow_acquire', {
          p_boot: this.worker.boot,
          p_commit: this.worker.commit,
        });
        // IDLE certifies a current COMPLETE SQL frame with no pending facts or due recovery.
        // Reuse it for readiness; the factory still rechecks epoch, frame, facts and finances.
        if (r.phase === 'IDLE') {
          this.completed = true;
          return;
        }
        if (['BUSY', 'RETRY_WAIT'].includes(String(r.phase))) return;
        if (
          typeof r.id !== 'string' ||
          typeof r.token !== 'string' ||
          !phases.includes(String(r.phase)) ||
          r.executionAuthorized !== false ||
          !Number.isSafeInteger(r.staged) ||
          Number(r.staged) < 0
        )
          throw Error('SHADOW_CYCLE_INVALID');
        this.cycle = { id: r.id, token: r.token, phase: String(r.phase), staged: Number(r.staged) };
        if (['NEW', 'STAGING'].includes(this.cycle.phase))
          this.cycle.frame = preparePlannerM3Frame(r.snapshot);
        this.observe({
          id: r.id,
          phase: r.phase,
          resumed: r.phase !== 'NEW',
          executionAuthorized: false,
        });
        return;
      }
      const c = this.cycle;
      let operation: string,
        payload: Row = {};
      if (c.phase === 'NEW') {
        operation = 'BEGIN';
        payload = c.frame!.metadata as unknown as Row;
      } else if (c.phase === 'STAGING') {
        if (!c.frame) throw Error('SHADOW_FRAME_REQUIRED');
        if (c.staged < c.frame.items.length) {
          operation = 'STAGE';
          payload = { items: c.frame.items.slice(c.staged, c.staged + 100) };
        } else operation = 'SEAL';
      } else operation = c.phase === 'APPLYING' ? 'APPLY' : 'CONSUME';
      const r = await this.rpc('qa_planner_v2_shadow_step', {
        p_id: c.id,
        p_token: c.token,
        p_operation: operation,
        p_payload: payload,
      });
      if (
        r.id !== c.id ||
        !phases.includes(String(r.phase)) ||
        r.executionAuthorized !== false ||
        !Number.isSafeInteger(r.staged) ||
        Number(r.staged) < c.staged
      )
        throw Error('SHADOW_STEP_RECEIPT_INVALID');
      if (r.phase !== c.phase)
        this.observe({ id: c.id, phase: r.phase, receipt: r.receipt, executionAuthorized: false });
      c.phase = String(r.phase);
      c.staged = Number(r.staged);
      if (c.phase === 'COMPLETE') {
        this.completed = true;
        this.cycle = undefined;
      }
    } catch (error) {
      const c = this.cycle;
      const code =
        error instanceof Error &&
        /^(SHADOW|M3|M41|M42A1|M43|M44)_[A-Z0-9_]{3,100}$/u.test(error.message)
          ? error.message
          : 'SHADOW_STEP_FAILED';
      if (c)
        await this.db
          .rpc('qa_planner_v2_shadow_failure', { p_id: c.id, p_token: c.token, p_code: code })
          .then(
            () => {},
            () => {},
          );
      this.observe({ id: c?.id, phase: 'FAILED', reason: code, executionAuthorized: false });
      this.cycle = undefined;
      throw Error('SHADOW_RECONCILIATION_RETRY_REQUIRED');
    } finally {
      this.busy = false;
    }
  }
}
