import { connectorOfficialSource, validateConnectorDefinition } from '@compra-car/core/agents';
import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';

/** Existing explicit-parent compatibility read. It neither activates a connector nor creates work. */
export async function readMmvShadowConnector(
  db: SupabaseClient,
  parent: string,
  scope: { brand: string; country: string },
) {
  assertLegacyServerRuntime();
  const [{ data: run, error: runError }, { data: findings, error: findingError }] =
    await Promise.all([
      db.from('agent_runs').select('brand,market,agent_type,status').eq('id', parent).single(),
      db.from('agent_findings').select('finding_type,proposal').eq('run_id', parent).limit(2),
    ]);
  if (
    runError ||
    findingError ||
    !run ||
    run.agent_type !== 'BRAND_CONNECTOR' ||
    run.status !== 'COMPLETED' ||
    run.brand !== scope.brand ||
    run.market !== scope.country ||
    findings?.length !== 1 ||
    !['NEW_BRAND_CONNECTOR', 'CONNECTOR_DRIFT'].includes(findings[0]!.finding_type)
  )
    throw Error('MMV_SHADOW_PARENT_INVALID');
  const proposal = validateConnectorDefinition(findings[0]!.proposal);
  if (proposal.brand !== scope.brand || proposal.market !== scope.country)
    throw Error('MMV_SHADOW_SCOPE_MISMATCH');
  return connectorOfficialSource(proposal);
}
