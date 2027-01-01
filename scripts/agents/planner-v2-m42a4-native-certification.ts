import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID, createHash } from 'node:crypto';

/** Current canonical scope and unchanged official-request verifier, not a dispatch permission. */
export async function certifyM44NativeHandoff(sql: (q: string) => Promise<string>) {
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-commercial-url.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101171245_qa_planner_v2_m42a4_native_handoff.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const mid = randomUUID(),
    mmv = randomUUID(),
    snapshot = randomUUID(),
    obligation = randomUUID(),
    product = '991173';
  const entity = { kind: 'PRODUCT', id: product, brand: 'GWM', market: 'BR' },
    goal = 'PRICE_RESEARCH';
  const key = JSON.stringify([JSON.stringify(['BR', 'GWM', 'PRODUCT', product]), goal]);
  const wire = JSON.stringify({
    model: 'gpt-4.1-mini-2025-04-14',
    store: false,
    max_output_tokens: 800,
    input: JSON.stringify({
      officialSources: [{ snapshotId: snapshot, fingerprint: 'a'.repeat(64) }],
    }),
  });
  const candidate = {
    productId: product,
    mmvId: mmv,
    snapshotId: snapshot,
    scope: 'native-probe:' + obligation,
    wire,
    hash: createHash('sha256').update(wire).digest('hex'),
    usd: 0.0019,
  };
  const lit = (v: unknown) => "'" + JSON.stringify(v).replaceAll("'", "''") + "'::jsonb";
  const result = await sql(`begin;
  update bootsy_planner_v2.obligations set decision=jsonb_set(decision,'{isObligation}','false');
  insert into public.catalog_models(id,brand,market,model,status) values('${mid}','GWM','BR','Native probe model','ACTIVE');
  insert into public.catalog_mmvs(id,model_id,brand,market,model,status,official_version_label) values('${mmv}','${mid}','GWM','BR','Native probe model','ACTIVE','Probe trim');
  insert into public.products(id,brand,model,version,model_year,mmv_id,is_active) values(${product},'GWM','Native probe model','Probe trim',2027,'${mmv}',true);
  insert into public.brand_connector_targets(id,brand,market,enabled) values('${snapshot}','GWM','BR',true);
  insert into public.brand_connectors(id,target_id,status,allowed_domains,source_entries) values('${snapshot}','${snapshot}','ACTIVE',array['official.invalid'],'[{"type":"MODEL_PAGE","url":"https://official.invalid/native-probe"}]');
  insert into public.agent_source_snapshots(id,brand,market,source_url,http_status,content_sha256,semantic_document,observed_at) values('${snapshot}','GWM','BR','https://official.invalid/native-probe',200,repeat('a',64),'{"revision":"28G.1"}',clock_timestamp());
  insert into public.cert_source_fixture(agent,brand,mmv,product,candidate) values('PRICE_INTELLIGENCE','GWM','${mmv}','${product}',${lit(candidate)});
  insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at)
   select '${obligation}',${lit(key)}#>>'{}',${lit(entity)},'${goal}',jsonb_build_object('state','WAITING_EVIDENCE','isObligation',true,'workRequired',true,'capability','ENTITY_SOURCE_RESEARCH@V1','financialClass','ZERO_PROVIDER','policyVersion',701,'entity',${lit(entity)},'factsRevision','native-probe-facts','evidenceRevision','source-probe'),id,clock_timestamp() from bootsy_planner_v2.ledger_frames order by created_at desc limit 1;
  do $t$ declare o bootsy_planner_v2.obligations;begin
   select * into strict o from bootsy_planner_v2.obligations where id='${obligation}';
   if bootsy_planner_v2.native_research_capability(o) is not null then raise exception 'NATIVE_MY_WAS_INFERRED';end if;
   insert into public.catalog_mmv_model_years(id,mmv_id,model_year,status) values(gen_random_uuid(),'${mmv}',2027,'ACTIVE');
   if bootsy_planner_v2.native_research_capability(o)<>'existing-price@V1' then raise exception 'NATIVE_SCOPE_NOT_RECOGNIZED';end if;
   perform bootsy_planner_v2.inspect_one_execution_evidence();
  end $t$;
  select jsonb_build_object('state',state,'reason',reason,'proof',proof,'candidateHash',candidate_hash,
   'capabilityAfterInspection',(select decision->>'capability' from bootsy_planner_v2.obligations where id='${obligation}'),
   'jobs',(select count(*) from bootsy_planner_v2.job_bindings where obligation_id='${obligation}')) from bootsy_planner_v2.execution_evidence where goal_key=${lit(key)}#>>'{}';rollback;`);
  const receipt = JSON.parse(result.split('\n').at(-1)!);
  assert.equal(receipt.state, 'REQUEST_READY', JSON.stringify(receipt));
  assert.equal(receipt.proof.capability, 'existing-price@V1');
  assert.equal(receipt.proof.applicationAuthorized, false);
  assert.equal(receipt.jobs, 0);
  assert.equal(receipt.capabilityAfterInspection, 'ENTITY_SOURCE_RESEARCH@V1');
  return {
    version: 'M44_NATIVE_HANDOFF_SQL_V1',
    isolated: true,
    receipt,
    qaConnections: 0,
    providerCalls: 0,
    limitation:
      'Canonical rows and source candidate are explicit fixtures; native scope selection and official request verifier are real SQL. No executor claim is asserted by this receipt.',
  };
}
