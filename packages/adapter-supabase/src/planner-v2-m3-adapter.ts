import type { PlannerM3Frame } from './planner-v2-m3-ledger';
import { preparePlannerM3Frame } from './planner-v2-m3-ledger';
import { PLANNER_V2_M3_SELECT } from './planner-v2-m3-reader';
import { assertLegacyServerRuntime } from './client';
type M3Rpc =
  | 'qa_planner_v2_m3_begin'
  | 'qa_planner_v2_m3_stage'
  | 'qa_planner_v2_m3_seal'
  | 'qa_planner_v2_m3_step'
  | 'qa_planner_v2_m3_consume';
export interface PlannerM3Transport {
  readonly projectId: string;
  select(sql: string): Promise<unknown>;
  rpc(name: M3Rpc, args: Readonly<Record<string, unknown>>): Promise<unknown>;
}
/** Opt-in metadata adapter, deliberately not imported by polling, Web or Worker. */
export function createPlannerM3LedgerAdapter(transport: PlannerM3Transport) {
  assertLegacyServerRuntime();
  if (transport.projectId !== 'shfsjyjxmgwnlexmdkcs') throw Error('M3_QA_ONLY');
  return {
    async capture() {
      return preparePlannerM3Frame(await transport.select(PLANNER_V2_M3_SELECT));
    },
    async materialize(id: string, frame: PlannerM3Frame, maxBatches = 1) {
      if (!Number.isSafeInteger(maxBatches) || maxBatches < 1 || maxBatches > 100)
        throw Error('M3_BATCH_BOUND_REQUIRED');
      const begin = (await transport.rpc('qa_planner_v2_m3_begin', {
        p_id: id,
        p_metadata: frame.metadata,
      })) as { cursor: string; status: string };
      // Idempotent staging can be retried after failure without replacing a captured frame.
      for (let i = 0; i < frame.items.length; i += 100)
        await transport.rpc('qa_planner_v2_m3_stage', {
          p_id: id,
          p_items: frame.items.slice(i, i + 100),
        });
      await transport.rpc('qa_planner_v2_m3_seal', { p_id: id });
      let cursor = begin.cursor,
        status = begin.status;
      for (let i = 0; i < maxBatches && status !== 'COMPLETE'; i++) {
        const page = (await transport.rpc('qa_planner_v2_m3_step', {
          p_id: id,
          p_after: cursor,
          p_limit: 100,
        })) as { cursor: string; status: string };
        if (!page.cursor || !['REPLAY', 'SEALED', 'COMPLETE'].includes(page.status))
          throw Error('M3_STEP_RECEIPT_INVALID');
        cursor = page.cursor;
        status = page.status;
      }
      return { id, cursor, status, executionAuthorized: false as const };
    },
    consumeCompletedFrontier(id: string) {
      return transport.rpc('qa_planner_v2_m3_consume', { p_id: id, p_limit: 100 });
    },
  };
}
