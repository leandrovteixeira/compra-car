import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44BrandGate(sql: (q: string) => Promise<string>) {
  const definition = () =>
    sql("select pg_get_functiondef('public.qa_s28b_can_start_fipe(uuid)'::regprocedure)");
  const before = await definition();
  const acl = await sql(
    "select proacl::text from pg_proc where oid='public.qa_s28b_can_start_fipe(uuid)'::regprocedure",
  );
  await sql(
    // The financial-only fixture deliberately omits native producer dependencies. Native runtime
    // restores that complete closure and proves the same predicate through the existing Worker.
    'begin;set local check_function_bodies=off;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101212626_qa_planner_v2_m42a4_canonical_brand_gate.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  assert.equal(
    await definition(),
    before.replace(
      "evidence->>'brand'=j.brand",
      "public.qa_s28f_key(evidence->>'brand')=public.qa_s28f_key(j.brand)",
    ),
  );
  assert.equal(
    await sql(
      "select proacl::text from pg_proc where oid='public.qa_s28b_can_start_fipe(uuid)'::regprocedure",
    ),
    acl,
  );
  const cases = JSON.parse(
    await sql(
      `select jsonb_agg(jsonb_build_object('left',a,'right',b,'expected',expected,'actual',public.qa_s28f_key(a)=public.qa_s28f_key(b))) from (values ('GWM','GWM',true),('BAIC','BAIC',true),('Jeep','JEEP',true),('Kia','KIA',true),('VW','VOLKSWAGEN',true),('Jeep','KIA',false),('GWM','BAIC',false)) c(a,b,expected)`,
    ),
  );
  for (const c of cases) assert.equal(c.actual, c.expected);
  return {
    version: 'M44_CANONICAL_BRAND_GATE_V1',
    cases,
    otherPredicatesUnchanged: true,
    grantsUnchanged: true,
    providerCalls: 0,
  };
}
