import type { LegacySupabaseClient } from './client';

export type BrandPlannerDispatchRequest = Readonly<{
  expectedRevision: number;
  actorId: string;
  proposals: readonly unknown[];
  simulate?: boolean;
}>;

export function createBrandPlannerSupabaseAdapter(client: LegacySupabaseClient) {
  return {
    async readStageProposal(input: {
      agent: string;
      brand: string;
      target: unknown;
      handoffRef?: string;
    }): Promise<unknown> {
      const { data, error } = await client.rpc('qa_s28b_stage_proposal', {
        p_agent: input.agent,
        p_brand: input.brand,
        p_target: input.target,
        p_handoff: input.handoffRef ?? null,
      });
      if (error) throw error;
      return data;
    },
    async readFipeProposal(mmvId: string): Promise<unknown> {
      const { data, error } = await client.rpc('qa_s28b_fipe_proposal', { p_mmv: mmvId });
      if (error) throw error;
      return data;
    },
    async recordSettings(input: {
      expectedRevision: number;
      actorId: string;
      settings: unknown;
      reason: string;
    }): Promise<unknown> {
      const { data, error } = await client.rpc('qa_s28b_record_planner_policy', {
        p_expected: input.expectedRevision,
        p_actor: input.actorId,
        p_settings: input.settings,
        p_reason: input.reason,
      });
      if (error) throw error;
      return data;
    },
    async materializeWork(input: BrandPlannerDispatchRequest): Promise<unknown> {
      const { data, error } = await client.rpc('qa_s28b_materialize_work', {
        p_expected: input.expectedRevision,
        p_candidates: input.proposals,
        p_actor: input.actorId,
        p_simulate: input.simulate !== false,
      });
      if (error) throw error;
      return data;
    },
  };
}
