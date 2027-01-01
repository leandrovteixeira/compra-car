import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';
export interface WatcherChainHealth {
  revision: 'WATCHER_CHAIN_V1';
  status: string;
  agentEnabled: boolean;
  lastJobAt: string | null;
  lastFeedAt: string | null;
  lastAnalysisAt: string | null;
  articles: number;
  analyses: number;
  candidates: number;
  plannerHints: number;
  canonicalHandoffs: number;
  schedule?: {
    allowed: boolean;
    autoRun: boolean;
    frequency: number;
    nextAt: string | null;
    timezone: 'America/Sao_Paulo';
  };
  analysisAdmission?: string;
}
export async function readWatcherChainHealth(client: SupabaseClient): Promise<WatcherChainHealth> {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('qa_watcher_chain_health');
  if (error || data?.revision !== 'WATCHER_CHAIN_V1')
    throw Error('WATCHER_CHAIN_HEALTH_UNAVAILABLE');
  return data as WatcherChainHealth;
}
