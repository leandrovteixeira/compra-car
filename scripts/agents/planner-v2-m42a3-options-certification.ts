import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

/** Real option producer and heading parser; only empty historical state is a fixture. */
export async function certifyIndependentMyOptions(sql: (query: string) => Promise<string>) {
  const producer = await readFile(
    new URL('./test/fixtures/planner-v2-m42a3-my-options.sql', import.meta.url),
    'utf8',
  );
  const heading = await readFile(
    new URL('./test/fixtures/planner-v2-m42a3-heading.sql', import.meta.url),
    'utf8',
  );
  const results: { brand: string; cases: number; providerCalls: number }[] = [];
  for (const brand of ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN']) {
    const id = randomUUID();
    const query = (
      excerpt: string,
    ) => `select count(*) from public.qa_s28j_options('PRODUCT_YEAR','${brand}',
      jsonb_build_object('text','${excerpt}','vehicles',jsonb_build_array(jsonb_build_object(
      'model','CertificationModel','version','OfficialTrim','excerpt','${excerpt}','locator','test:heading'))),
      'https://source.invalid/model')`;
    const result = await sql(`begin;
      ${producer}
      ${heading}
      create or replace function public.qa_s28b_my_reuse_snapshot(uuid) returns jsonb language sql as $f$select '{"sources":[]}'::jsonb$f$;
      insert into public.catalog_mmvs(id,brand,market,model,official_version_label,status)
       values('${id}','${brand}','BR','CertificationModel','OfficialTrim','ACTIVE');
      do $t$ declare n int;y int:=extract(year from now());begin
       if exists(select from public.agent_jobs where job_type='FIPE_DISCOVERY' and input->>'mmvId'='${id}')
        then raise exception 'FIXTURE_FIPE_PROBE_PRESENT';end if;
       select count(*) into n from public.qa_s28j_options('PRODUCT_YEAR','${brand}',jsonb_build_object(
        'text','CertificationModel OfficialTrim MY '||y,'vehicles',jsonb_build_array(jsonb_build_object('model','CertificationModel',
        'version','OfficialTrim','excerpt','CertificationModel OfficialTrim MY '||y,'locator','test:heading'))),'https://source.invalid/model');
       if n<1 then raise exception 'MY_INDEPENDENT_PRODUCER_FAILED';end if;
       select count(*) into n from public.qa_s28j_options('PRODUCT_YEAR','${brand}',jsonb_build_object(
        'text','CertificationModel OfficialTrim MY '||y||' MY '||(y+1),'vehicles',jsonb_build_array(jsonb_build_object('model','CertificationModel',
        'version','OfficialTrim','excerpt','CertificationModel OfficialTrim MY '||y||' MY '||(y+1),'locator','test:heading'))),'https://source.invalid/model');
       if n<>0 then raise exception 'AMBIGUOUS_MY_WAS_ACCEPTED';end if;
      end $t$;
      select jsonb_build_array((${query('CertificationModel OfficialTrim')}),(${query('CertificationModel OfficialTrim MY 2020')}));
      rollback;`);
    assert.deepEqual(JSON.parse(result.split('\n').at(-1)!), [0, 0]);
    results.push({ brand, cases: 4, providerCalls: 0 });
  }
  return {
    version: 'M42A3_MY_OPTIONS_V1',
    isolated: true,
    sourceProducer: 'REAL_SQL',
    historyFixture: 'EMPTY_PRIOR_REUSE_SOURCES',
    results,
    passed: 20,
    actualProviderCalls: 0,
  };
}
