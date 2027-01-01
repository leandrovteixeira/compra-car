import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44IdentityScope(
  sql: (q: string) => Promise<string>,
  nativeInput = false,
) {
  if ((await sql("select to_regprocedure('public.qa_legacy_mmv_label(text)') is null")) === 't') {
    const source = JSON.parse(
      await readFile(
        new URL('./test/fixtures/planner-v2-m42a4-native-producers.json', import.meta.url),
        'utf8',
      ),
    );
    const definition = source.functions.find(
      (f: { name: string }) => f.name === 'qa_legacy_mmv_label',
    );
    assert.ok(definition, 'CANONICAL_NORMALIZER_SOURCE_MISSING');
    await sql(definition.definition);
  }
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101205834_qa_planner_v2_m42a4_identity_card_scope.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  if (!nativeInput)
    return {
      version: 'M44_IDENTITY_CARD_SCOPE_SQL_V1',
      ddlInstalled: true,
      canonicalCases: 0,
      nativeCertification: 'SEPARATE_NATIVE_RUNTIME_REQUIRED',
    };
  await sql(`begin;set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';
   do $test$ declare o bootsy_planner_v2.obligations;c jsonb;m public.catalog_models;v public.catalog_mmvs;begin
    o.goal:='DISCOVER_MODELS';o.entity_ref:='{"kind":"BRAND","id":"BAIC","brand":"BAIC","market":"BR"}';
    c:='{"option":{"model":"Arcfox T1","version":"PRO"}}';
    if not bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'NEW_OFFICIAL_MODEL_SCOPE_REQUIRED';end if;
    select * into strict m from public.catalog_models where id='785b0322-ce51-4a20-afb1-7ede176dae38';
    o.entity_ref:='{"kind":"BRAND","id":"GWM","brand":"GWM","market":"BR"}';
    c:='{"option":{"model":"Ora 03","version":"EV58"}}';
    if bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'KNOWN_MODEL_MUST_NOT_CONSUME_MMV_REQUEST';end if;
    o.goal:='DISCOVER_MMVS';o.entity_ref:=jsonb_build_object('kind','MM','id',m.id,'brand',m.brand,'market',m.market);
    if not bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'NEW_MMV_SCOPE_REQUIRED_WITHOUT_PRODUCT_OR_MY';end if;
    if bootsy_planner_v2.identity_card_scope_matches(o,jsonb_set(c,'{option,version}','null')) then raise exception 'NULL_COMMERCIAL_TRIM_ACCEPTED';end if;
    select mm.* into strict v from public.catalog_mmvs mm join public.products p on p.mmv_id=mm.id where p.id=1354;
    select * into strict m from public.catalog_models where id=v.model_id;
    o.entity_ref:=jsonb_build_object('kind','MM','id',m.id,'brand',m.brand,'market',m.market);
    c:=jsonb_build_object('option',jsonb_build_object('model',m.model,'version',v.official_version_label));
    if bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'EXISTING_ACTIVE_MMV_DUPLICATED';end if;
    update public.catalog_mmvs set status='INACTIVE' where id=v.id;
    if bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'EXISTING_HISTORICAL_MMV_DUPLICATED';end if;
    o.goal:='DISCOVER_MODELS';o.entity_ref:=jsonb_build_object('kind','BRAND','id',m.brand,'brand',m.brand,'market',m.market);
    update public.catalog_models set status='INACTIVE' where id=m.id;
    if bootsy_planner_v2.identity_card_scope_matches(o,c) then raise exception 'EXISTING_HISTORICAL_MODEL_DUPLICATED';end if;
   end $test$;rollback;`);
  return {
    version: 'M44_IDENTITY_CARD_SCOPE_SQL_V1',
    ddlInstalled: true,
    canonicalCases: 7,
    historyPreserved: true,
    rolledBack: true,
    productsInvented: 0,
    qaConnections: 0,
    providerCalls: 0,
  };
}
