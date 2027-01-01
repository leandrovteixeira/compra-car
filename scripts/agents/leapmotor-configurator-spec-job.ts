/** Spec Agent source adapter: official Leapmotor configurator equipment, QA review only.
 * Runs inside the existing Spec queue. Never writes product_specs or aliases.
 * If configurator defaults to BEV for a REEV target, fail before any findings.
 */
import { createHash, randomUUID } from 'node:crypto';
import { readLeapmotorConfiguratorEquipment27 } from './leapmotor-configurator-equipment';
import {
  classifySupervisedSpecClaims27,
  type SupervisedSpecCatalog27,
  type SupervisedSpecAlias27,
} from '@compra-car/core/agents';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { AgentPlatformSupabaseAdapter } from '@compra-car/adapter-supabase';
import type { AgentRunBundle, AgentObject } from '@compra-car/core/agent-platform';
type Db = ReturnType<typeof createLegacySupabaseClient>;
export async function runLeapmotorConfiguratorSpecQa(input: {
  db: Db;
  jobId: string;
  createdAt: string;
  productId: number;
  url: string;
  brand: string;
  probeOnly?: boolean;
}): Promise<{
  runId: string;
  equipment: number;
  reviewFindings: number;
  aliasMatches: number;
  aiCalls: 0;
}> {
  if (
    input.brand !== 'Leapmotor' ||
    ![1011, 1216, 1237].includes(input.productId) ||
    !/^[0-9a-f-]{36}$/iu.test(input.jobId)
  )
    throw Error('SPEC_CONFIG_SCOPE_INVALID');
  const { data: product, error: pErr } = await input.db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', input.productId)
    .maybeSingle();
  // Probe-only never publishes findings or values; a BEV product may be
  // present before its MMV identity has been resolved in the canonical catalog.
  if (
    pErr ||
    !product ||
    (!input.probeOnly && !product.mmv_id) ||
    product.brand !== 'Leapmotor' ||
    product.model !== 'B10'
  )
    throw Error('SPEC_CONFIG_PRODUCT_INVALID');
  const variant =
    product.version === 'Ultra-Híbrido' ? 'REEV' : product.version === 'EV' ? 'BEV' : null;
  if (!variant) throw Error('SPEC_CONFIG_VARIANT_NOT_SUPPORTED');
  const source = await readLeapmotorConfiguratorEquipment27({
    url: input.url,
    expectedModel: 'B10',
    expectedVersion: variant,
  });
  // Parameter year is not manufacturer MY proof. Do not infer new MY from
  // URL parameters; this is a conservative source-only review by product.
  if (source.yearExplicit !== null && source.yearExplicit !== Number(product.model_year))
    throw Error('SPEC_CONFIG_YEAR_HINT_CONFLICT');
  if (input.probeOnly) {
    const now = new Date().toISOString();
    const run: AgentRunBundle['run'] = {
      id: input.jobId,
      agentType: 'SPEC_INTELLIGENCE',
      status: 'COMPLETED',
      market: 'BR',
      brand: 'Leapmotor',
      provider: 'deterministic',
      runMode: 'OFFICIAL_CONFIGURATOR_SOURCE_PROBE',
      schemaVersion: 'CONFIGURATOR-PREFLIGHT.1',
      startedAt: input.createdAt,
      completedAt: now,
      input: {
        productId: input.productId,
        sourceUrl: source.url,
        sourceSha256: source.hash,
        selectedVersion: variant,
      },
      summary: {
        detectedEquipment: source.items.length,
        verifiedVersion: variant,
        modelYearVerified: false,
        reviewFindings: 0,
        aiCalls: 0,
        estimatedCostUsd: 0,
        canonicalWrites: false,
        productSpecWrites: false,
        sourceStatus: 'HTML_EQUIPMENT_READ_SUCCESS',
      },
      configSnapshot: { qaOnly: true, probeOnly: true, sourceKind: 'CONFIGURATOR' },
      error: null,
      sourceCommitSha: null,
      createdBy: null,
      createdAt: now,
      updatedAt: now,
    };
    await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle({ run, findings: [] });
    return {
      runId: input.jobId,
      equipment: source.items.length,
      reviewFindings: 0,
      aliasMatches: 0,
      aiCalls: 0,
    };
  }
  const { data: rows, error: catErr } = await input.db
    .from('specs')
    .select('id,code,type,display_pt,detail_pt,detail,unit')
    .eq('is_active', true)
    .limit(2000);
  if (catErr || !rows?.length) throw Error('SPEC_CONFIG_CATALOG_UNAVAILABLE');
  const catalog: SupervisedSpecCatalog27[] = rows.map((r) => ({
    id: String(r.id),
    code: String(r.code),
    label: String(r.display_pt ?? r.detail_pt ?? r.detail ?? ''),
    kind: r.type,
    unit: r.unit ?? null,
  }));
  const { data: rawAliases, error: aliasErr } = await input.db
    .from('spec_field_aliases')
    .select('alias,target_spec_id,value_type,source_context_key')
    .eq('status', 'CONFIRMED')
    .eq('locale', 'pt-BR')
    .limit(2000);
  if (aliasErr) throw Error('SPEC_CONFIG_ALIASES_UNAVAILABLE');
  const targets = new Map(catalog.map((c) => [c.id, c]));
  const aliases: SupervisedSpecAlias27[] = (rawAliases ?? []).flatMap((a) => {
    if (!['GLOBAL', 'LEAPMOTOR'].includes(String(a.source_context_key).toUpperCase())) return [];
    const target = targets.get(String(a.target_spec_id));
    return target && target.kind === a.value_type
      ? [{ label: String(a.alias), specCode: target.code, approved: true }]
      : [];
  });
  const claims = source.items.map((item) => ({
    ordinal: item.ordinal,
    page: 1,
    label: item.label,
    rawLabel: item.label,
    kind: item.kind,
    unit: null,
    rawValue: item.rawValue,
  }));
  const reconciled = classifySupervisedSpecClaims27({
    brand: 'Leapmotor',
    model: 'B10',
    version: String(product.version),
    modelYear: Number(product.model_year),
    documentSha256: source.hash,
    claims,
    catalog,
    aliases,
  });
  const now = new Date().toISOString(),
    byOrd = new Map(source.items.map((i) => [i.ordinal, i]));
  const findings: AgentRunBundle['findings'] = reconciled
    .filter((c) => c.requiresReview)
    .map((c) => {
      const id = randomUUID(),
        raw = byOrd.get(c.ordinal)!;
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint: c.fingerprint,
          subjectKey: JSON.stringify([
            'BR',
            input.productId,
            product.model_year,
            source.hash,
            c.ordinal,
          ]),
          title: ('Leapmotor B10 · ' + c.label).slice(0, 500),
          summary:
            'Equipment listed by official OEM configurator. Review source and canonical mapping.',
          confidence: null,
          requiresReview: true,
          subject: {
            brand: 'Leapmotor',
            model: 'B10',
            officialVersionLabel: product.version,
            productId: input.productId,
            modelYear: Number(product.model_year),
          } as AgentObject,
          proposal: {
            action: c.status,
            reviewOnly: true,
            sourceLabel: c.label,
            rawValue: 'presente',
            kind: 'binary',
            inputUnit: null,
            candidateCodes: [...c.candidateCodes],
            sourcePage: 1,
          } as AgentObject,
          payload: {
            reasonCode: c.status,
            sourceUrl: source.url,
            sourceExcerpt: raw.sourceExcerpt,
            sourceDocumentSha256: source.hash,
            sourceAuthority: 'MANUFACTURER_CONFIGURATOR_REVIEW_ONLY',
            sourceVersionVerified: variant,
            sourceModelYearVerified: false,
            reviewOnly: true,
            canonicalWrites: false,
            productSpecWrites: false,
          } as AgentObject,
          createdAt: now,
          updatedAt: now,
        },
        evidence: [
          {
            id: randomUUID(),
            findingId: id,
            sourceType: 'CONFIGURATOR',
            sourceUrl: source.url,
            sourceDomain: 'www.leapmotor.com.br',
            title: 'Monte seu B10 — ' + String(product.version),
            excerpt: raw.sourceExcerpt,
            evidenceFingerprint: createHash('sha256')
              .update(source.hash + ':' + raw.ordinal)
              .digest('hex'),
            metadata: {
              sourceHash: source.hash,
              verifiedVersion: variant,
              sourceScope: 'CONFIGURATOR_SELECTED_TRIM_REVIEW_ONLY',
              modelYearVerified: false,
            },
            capturedAt: now,
            createdAt: now,
          },
        ],
      };
    });
  const run: AgentRunBundle['run'] = {
    id: input.jobId,
    agentType: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: 'Leapmotor',
    provider: 'deterministic',
    runMode: 'OFFICIAL_CONFIGURATOR_EQUIPMENT_REVIEW',
    schemaVersion: 'CONFIGURATOR-ITEMS.1',
    startedAt: input.createdAt,
    completedAt: now,
    input: {
      productId: input.productId,
      modelYear: Number(product.model_year),
      sourceUrl: source.url,
      sourceSha256: source.hash,
      verifiedVersion: variant,
    },
    summary: {
      extractedClaims: source.items.length,
      reviewFindings: findings.length,
      approvedAliasMatches: reconciled.filter((c) => c.status === 'MATCHED_ALIAS').length,
      semanticSuggestions: reconciled.filter((c) => c.status === 'SPEC_AMBIGUOUS').length,
      modelYearApplicability: 'SOURCE_MY_UNVERIFIED_REVIEW_ONLY',
      sourceVersionVerified: true,
      aiCalls: 0,
      estimatedCostUsd: 0,
      canonicalWrites: false,
      productSpecWrites: false,
    },
    configSnapshot: { qaOnly: true, sourceKind: 'CONFIGURATOR', reviewOnly: true },
    error: null,
    sourceCommitSha: null,
    createdBy: null,
    createdAt: now,
    updatedAt: now,
  };
  await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle({ run, findings });
  return {
    runId: input.jobId,
    equipment: source.items.length,
    reviewFindings: findings.length,
    aliasMatches: source.items.length - findings.length,
    aiCalls: 0,
  };
}
