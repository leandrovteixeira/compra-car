import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { extractSourceDocument } from '@compra-car/core/agents';
import { loadM44ActualSources } from './planner-v2-m42a4-actual-sources';

type Sql = (q: string) => Promise<string>;
type Row = Record<string, unknown>;
const text = (v: unknown) => "'" + String(v).replaceAll("'", "''") + "'";
const json = (v: unknown) => text(JSON.stringify(v)) + '::jsonb';
const sha = (v: string) => createHash('sha256').update(v).digest('hex');
const escapeHtml = (s: string) =>
  s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
const readJson = async (path: string) =>
  JSON.parse(await readFile(new URL(path, import.meta.url), 'utf8'));

function functionStatements(source: string, name: string) {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
  const matches = [
    ...source.matchAll(
      new RegExp('create\\s+(?:or\\s+replace\\s+)?function\\s+' + escaped + '\\s*\\(', 'giu'),
    ),
  ];
  return matches.map((m) => {
    const rest = source.slice(m.index),
      tag = /\bas\s+(\$[a-z0-9_]*\$)/iu.exec(rest);
    assert.ok(tag, 'NATIVE_READER_FUNCTION_BODY_NOT_FOUND: ' + name);
    const start = tag.index + tag[0].length,
      end = rest.indexOf(tag[1]!, start);
    assert.ok(end >= start, 'NATIVE_READER_FUNCTION_BODY_UNTERMINATED');
    return (
      rest
        .slice(0, end + tag[1]!.length)
        .replace(/^create\s+(?:or\s+replace\s+)?function/iu, 'create or replace function') + ';'
    );
  });
}

/** Uses the repository's real MVCC readers, preserving the M43/M44 epoch-aware outer wrappers. */
export async function restoreM44NativeReaders(sql: Sql) {
  const source = async (file: string) =>
    readFile(new URL('../../supabase/migrations/' + file, import.meta.url), 'utf8');
  const context = await source('20261231134720_qa_planner_v2_m2_read_compatibility.sql');
  const bounded = await source('20261231142054_qa_planner_v2_m2_bounded_read_context.sql');
  for (const body of [
    ...functionStatements(context, 'public.qa_planner_v2_read_context'),
    ...functionStatements(bounded, 'public.qa_planner_v2_read_context'),
  ])
    await sql(body);
  const m3 = await source('20261231161940_qa_planner_v2_m3_snapshot_boundary.sql');
  const base = functionStatements(m3, 'public.qa_planner_v2_m3_snapshot')[0];
  assert.ok(base, 'NATIVE_M3_MVCC_READER_MISSING');
  await sql(base.replace('public.qa_planner_v2_m3_snapshot', 'bootsy_authority.m3_snapshot_v3'));
  const execution = await source('20261231233937_qa_planner_v2_m42a1_evidence_read_contract.sql');
  for (const body of functionStatements(execution, 'bootsy_planner_v2.m42a1_previous_snapshot'))
    await sql(body);
  const wrapper = functionStatements(execution, 'public.qa_planner_v2_m3_snapshot')[0];
  assert.ok(wrapper, 'NATIVE_EXECUTION_METADATA_READER_MISSING');
  await sql(wrapper.replace('public.qa_planner_v2_m3_snapshot', 'public.m42a3_previous_snapshot'));
  await sql(
    "revoke all on function public.m42a3_previous_snapshot(),bootsy_authority.m3_snapshot_v3(),bootsy_planner_v2.m42a1_previous_snapshot() from public,anon,authenticated,service_role;notify pgrst,'reload schema';",
  );
  return {
    version: 'M44_REAL_MVCC_READER_RESTORE_V1',
    source: 'EXISTING_APPROVED_M2_M3_M42A1_SQL',
    operationalRootsAdded: 0,
    qaConnections: 0,
  };
}

/** Disposable input data only. Product identities are frozen existing QA identities, never pre-product stand-ins. */
export async function seedM44NativeSources(sql: Sql) {
  const hydration = await loadM44ActualSources(sql, 'MISSING_COMPATIBILITY');
  const definitions = (await readJson(
    './test/fixtures/planner-v2-m42a4-native-producers.json',
  )) as { functions: { name: string; definition: string }[] };
  const restore = [
    'qa_s28j_candidates',
    'qa_s28j_options',
    'qa_s28k_heading',
    'qa_s28b_fipe_proposal',
  ];
  for (const name of restore) {
    const d = definitions.functions.find((f) => f.name === name);
    assert.ok(d, 'NATIVE_SOURCE_DEFINITION_MISSING: ' + name);
    await sql('set check_function_bodies=off;' + d.definition);
  }
  // Reapply the approved M43 producer contract after replacing the old financial test stubs.
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101010127_qa_planner_v2_m42a3_my_independence.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const identities = (await readJson(
    '../../docs/agents/receipts/planner-v2-m42a4-native-identities-readonly.json',
  )) as { models: Row[]; mmvs: Row[] };
  const preMmv = (await readJson(
    '../../docs/agents/receipts/planner-v2-m42a4-premmv-readonly.json',
  )) as { models: Row[] };
  const canonical = (await readJson(
    '../../docs/agents/receipts/planner-v2-m42a4-canonical-readonly.json',
  )) as { products: Row[] };
  const years = (await readJson(
    '../../docs/agents/receipts/planner-v2-m42a4-canonical-years-readonly.json',
  )) as { years: Row[] };
  const productIds = [1354, 1233, 1220, 1234];
  const products = canonical.products.filter((p) => productIds.includes(Number(p.id)));
  assert.equal(products.length, 4, 'EXISTING_CANONICAL_PRODUCTS_NOT_AVAILABLE');
  assert.ok(products.every((p) => p.myActive === true));
  // The fixture's coverage starts incomplete. No publication, real QA write or fabricated product identity.
  // The incomplete catalog retains observed pre-product MMVs; the Brand card is a different real model.
  for (const m of [...identities.models, ...preMmv.models])
    await sql(`insert into public.catalog_models(id,brand,market,model,status,source)
    values(${text(m.id)},${text(m.brand)},${text(m.market)},${text(m.model)},'ACTIVE',${json(m.source)}) on conflict(id) do nothing`);
  for (const m of identities.mmvs)
    await sql(`insert into public.catalog_mmvs(id,model_id,identity_key,brand,market,model,official_version_label,powertrain_label,status)
    values(${text(m.id)},${text(m.model_id)},${text(m.identity_key)},${text(m.brand)},${text(m.market)},${text(m.model)},${text(m.official_version_label)},${m.powertrain_label === null ? 'null' : text(m.powertrain_label)},'ACTIVE') on conflict(id) do nothing`);
  for (const y of years.years)
    await sql(`insert into public.catalog_mmv_model_years(id,mmv_id,model_year,source_finding_id,last_confirmed_finding_id,status)
    values(${text(y.id)},${text(y.mmv_id)},${Number(y.model_year)},${text(y.source_finding_id)},${text(y.last_confirmed_finding_id)},'ACTIVE') on conflict(id) do nothing`);
  for (const p of products)
    await sql(`insert into public.products(id,brand,model,version,model_year,mmv_id,is_active,is_public)
    values(${Number(p.id)},${text(p.brand)},${text(p.model)},${text(p.version)},${Number(p.modelYear)},${text(p.mmvId)},true,false) on conflict(id) do nothing`);
  await sql(`insert into public.specs(id,group_name,equipment_group,spec_set,detail,code,type,is_active,display_pt,detail_pt)
    values(991234,'Isolated fixture','Isolated fixture','Isolated fixture','Isolated fixture','M44_HOLOGRAPHIC_GUIDANCE','binary',true,
      'Assistente holografico comunicacao luminosa','Equipamento explicitamente descrito na fonte de teste') on conflict(id) do nothing`);

  const documents: { brand: string; url: string; html: string }[] = [];
  const hosts: Record<string, string> = {
    JEEP: 'www.jeep.com.br',
    KIA: 'www.kia.com.br',
    VW: 'www.vw.com.br',
    VOLKSWAGEN: 'www.vw.com.br',
    GWM: 'www.gwmmotors.com.br',
    BAIC: 'www.baicauto.com.br',
  };
  for (const p of products) {
    const brand = String(p.brand).toUpperCase() === 'VW' ? 'Volkswagen' : String(p.brand),
      model = String(p.canonicalModel),
      version = String(p.canonicalVersion),
      year = Number(p.modelYear);
    const url = `https://${hosts[brand.toUpperCase()]}/${model.toLowerCase().replaceAll(' ', '-')}-m44-${p.id}`;
    const body =
      brand.toUpperCase() === 'KIA'
        ? `<main><h1>Kia ${escapeHtml(model)}</h1><a href="#core" role="tab">${escapeHtml(version)}</a><div role="tabpanel" id="core"><h2 class="versao-name">${escapeHtml(model + ' ' + version)}</h2><p>Ano ${year}, Modelo ${year}</p><ul><li>• Assistente holografico comunicacao luminosa</li></ul></div></main>`
        : `<main><h1>${escapeHtml(model)}</h1><p>${escapeHtml(model + ' ' + version)} MY ${year}</p></main><script type="application/ld+json">${JSON.stringify({ '@type': 'Car', brand, model, vehicleConfiguration: version, vehicleModelDate: String(year) })}</script>`;
    documents.push({ brand, url, html: body });
  }
  const yearMmv = identities.mmvs.find((m) => m.id === '26998c4a-1a43-4d79-b6bb-ce9b0cf23401')!;
  documents.push({
    brand: 'GWM',
    url: 'https://www.gwmmotors.com.br/ora-5-m44-year',
    html: `<main><h1>Ora 5</h1><p>Ora 5 BEV45 MY ${new Date().getUTCFullYear() + 1}</p></main><script type="application/ld+json">${JSON.stringify({ '@type': 'Car', brand: 'GWM', model: 'Ora 5', vehicleConfiguration: 'BEV45' })}</script>`,
  });
  documents.push({
    brand: 'BAIC',
    url: 'https://www.baicauto.com.br/arcfox-t1',
    html: '<main><h1>Arcfox T1</h1><p>versões • Arcfox T1 PRO R$ 129.900 • Conteudo simulado em ambiente isolado; nenhum preco sera publicado.</p></main>',
  });
  documents.push({
    brand: 'GWM',
    url: 'https://www.gwmmotors.com.br/ora-03',
    html: '<main><h1>Ora 03</h1><p>versões • Ora 03 EV58 R$ 169.990 • Oferta de teste em ambiente isolado.</p></main>',
  });

  const snapshots: {
    id: string;
    brand: string;
    url: string;
    contentSha256: string;
    document: unknown;
  }[] = [];
  const byBrand = new Map<string, typeof documents>();
  for (const d of documents) byBrand.set(d.brand, [...(byBrand.get(d.brand) ?? []), d]);
  for (const [brand, entries] of byBrand) {
    const existing = await sql(
      `select id from public.brand_connector_targets where brand_key=public.qa_s28f_key(${text(brand)}) and market='BR' limit 1`,
    );
    const id = existing || randomUUID();
    const connector =
      (await sql(
        `select id from public.brand_connectors where target_id='${id}' and status='ACTIVE' limit 1`,
      )) || randomUUID();
    await sql(`insert into public.brand_connector_targets(id,brand,brand_key,market,enabled,origin)
      values('${id}',${text(brand)},public.qa_s28f_key(${text(brand)}),'BR',true,'ISOLATED_NATIVE_SOURCE_FIXTURE') on conflict(id) do nothing;
      insert into public.brand_connectors(id,target_id,version,status,fingerprint,allowed_domains,source_entries)
      values('${connector}','${id}',1,'ACTIVE',${text(sha(JSON.stringify(entries)))},array[${text(new URL(entries[0]!.url).hostname)}],
        ${json(entries.map((d) => ({ type: 'MODEL_PAGE', url: d.url })))}) on conflict(id) do update set allowed_domains=excluded.allowed_domains,source_entries=excluded.source_entries,fingerprint=excluded.fingerprint`);
  }
  for (const d of documents) {
    const id = randomUUID(),
      observedAt = new Date().toISOString();
    const doc = extractSourceDocument({
      html: d.html,
      brand: d.brand,
      url: d.url,
      sourceType: 'MODEL_PAGE',
      observedAt,
      knownModels: ['Ora 5'],
    });
    assert.ok(doc, 'NATIVE_FIXTURE_SOURCE_NOT_PARSED: ' + d.url);
    const fingerprint = sha(d.html);
    await sql(`insert into public.agent_source_snapshots(id,brand,market,source_url,source_type,http_status,content_length,content_sha256,normalized_sha256,semantic_document,observed_at)
      values('${id}',${text(d.brand)},'BR',${text(d.url)},'MODEL_PAGE',200,${Buffer.byteLength(d.html)},'${fingerprint}','${fingerprint}',${json(doc)},${text(observedAt)})`);
    snapshots.push({ id, brand: d.brand, url: d.url, contentSha256: fingerprint, document: doc });
  }
  const sourceResults = JSON.parse(
    await sql(`select jsonb_build_object(
    'brandOptions',(select count(*) from public.qa_s28j_candidates('BRAND_CONNECTOR','BAIC')),
    'mmvOptions',(select count(*) from public.qa_s28j_candidates('BRAND_CONNECTOR','GWM')),
    'yearOptions',(select jsonb_agg(c) from public.qa_s28j_candidates('PRODUCT_YEAR','GWM') c where c->>'mmvId'=${text(yearMmv.id)}),
    'fipe',public.qa_s28b_fipe_proposal('1e61c710-60c5-4936-8cac-b3933e1b8f04'),
    'price',public.qa_s28i_candidate('PRICE_INTELLIGENCE','JEEP','1354',null),
    'spec',public.qa_s28i_candidate('SPEC_INTELLIGENCE','KIA','1233',null),
    'specTarget',(select public.qa_runtime_spec_target(p,pr) from public.qa_execution_policy_revisions p cross join public.products pr where pr.id=1233 order by p.version desc limit 1),
    'specPanel',(select public.qa_runtime_spec_panel(pr) from public.products pr where pr.id=1233),
    'fipeProbesBeforeYear',(select count(*) from public.agent_jobs where job_type='FIPE_DISCOVERY' and input->>'mmvId'=${text(yearMmv.id)}))`),
  );
  return {
    version: 'M44_NATIVE_SOURCE_FIXTURE_V1',
    hydration,
    productIds,
    canonicalIdentitySource: 'READ_ONLY_QA_IDENTITIES',
    coverageHistory: 'EXPLICIT_INCOMPLETE_ISOLATED_FIXTURE',
    sourceInput: 'SIMULATED_MANUFACTURER_HTML_PARSED_BY_EXISTING_EXTRACTOR',
    sourceResults,
    documents,
    snapshots,
    qaConnections: 0,
    providerCalls: 0,
  };
}
