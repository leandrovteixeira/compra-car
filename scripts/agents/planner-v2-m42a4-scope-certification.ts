import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44NativeScopes(
  sql: (q: string) => Promise<string>,
  nativeInput = false,
) {
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101202817_qa_planner_v2_m42a4_canonical_native_scopes.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  if (!nativeInput)
    return {
      version: 'M44_NATIVE_SCOPE_SQL_V1',
      ddlInstalled: true,
      canonicalScopesChecked: 0,
      nativeCertification: 'SEPARATE_NATIVE_RUNTIME_REQUIRED',
    };
  const result = JSON.parse(
    await sql(`select jsonb_agg(jsonb_build_object('product',p.id,'goal',g.goal,
    'capability',bootsy_planner_v2.native_research_capability((select o from jsonb_populate_record(null::bootsy_planner_v2.obligations,
     jsonb_build_object('goal',g.goal,'entity_ref',jsonb_build_object('kind','MMV','id',p.mmv_id,'brand',p.brand,'market','BR'))) o))))
    from public.products p cross join unnest(array['PRICE_RESEARCH','SPEC_RESEARCH']) g(goal) where p.id in(1354,1233,1220,1234)`),
  );
  assert.equal(result.length, 8, 'NATIVE_CANONICAL_SCOPE_INPUT_MISSING');
  for (const row of result)
    assert.equal(
      row.capability,
      row.goal === 'PRICE_RESEARCH' ? 'existing-price@V1' : 'existing-spec@V1',
    );
  return {
    version: 'M44_NATIVE_SCOPE_SQL_V1',
    ddlInstalled: true,
    canonicalScopesChecked: 8,
    result,
    qaConnections: 0,
    providerCalls: 0,
    productIdentitiesInvented: 0,
  };
}
