/** S27G: a bounded Brazilian OEM HTML spec intake, using the existing
 * source-claim classifier, run/finding/evidence ledger and canonical catalog.
 * No new approvals and no speculative product_specs writes.
 */
import { createHash, randomUUID } from 'node:crypto';
import {
  extractOfficialHtmlSpecClaims,
  decodeOfficialHtmlEntities,
} from '@compra-car/adapter-openai';
import {
  classifySupervisedSpecClaims27,
  type SupervisedSpecCatalog27,
  type SupervisedSpecAlias27,
} from '@compra-car/core/agents';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { AgentPlatformSupabaseAdapter } from '@compra-car/adapter-supabase';
import type { AgentRunBundle, AgentObject } from '@compra-car/core/agent-platform';
type Db = ReturnType<typeof createLegacySupabaseClient>;
const OFFICIAL_URL =
  'https://www.media.stellantis.com/br-pt/leapmotor/press/leapmotor-b10-ultra-hibrido-2027-amplia-a-unica-gama-com-tecnologia-reev-do-brasil';
const fingerprint = (s: string) => createHash('sha256').update(s).digest('hex');
const flatten = (html: string) =>
  decodeOfficialHtmlEntities(
    html
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/giu, ' ')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/giu, ' ')
      .replace(/<[^>]*>/gu, ' '),
  )
    .replace(/\s+/gu, ' ')
    .trim();
export async function preflightOfficialLeapmotorHtmlSpecQa(): Promise<{
  plain: string;
  hash: string;
}> {
  const source = await fetch(OFFICIAL_URL, {
    redirect: 'follow',
    headers: { accept: 'text/html', 'accept-language': 'pt-BR,pt;q=0.9' },
    signal: AbortSignal.timeout(30000),
  });
  const resolved = new URL(source.url);
  if (
    resolved.protocol !== 'https:' ||
    resolved.hostname !== 'www.media.stellantis.com' ||
    resolved.pathname !== new URL(OFFICIAL_URL).pathname
  )
    throw new Error('SPEC_HTML_OFFICIAL_REDIRECT_DENIED');
  if (!source.ok || source.status >= 300)
    throw new Error('SPEC_HTML_OFFICIAL_HTTP_' + source.status);
  if (!(source.headers.get('content-type') ?? '').includes('text/html'))
    throw new Error('SPEC_HTML_OFFICIAL_CONTENT_TYPE_INVALID');
  const html = await source.text();
  if (html.length < 2000 || html.length > 2_000_000) throw new Error('SPEC_HTML_SIZE_INVALID');
  const headings = [...html.matchAll(/<h1\b[^>]*>([\s\S]*?)<\/h1>/giu)].map((m) =>
    flatten(m[1] ?? '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/gu, '')
      .toLowerCase(),
  );
  const heading = headings.find((h) => h.includes('b10') && h.includes('ultra-hibrido')) ?? '';
  if (
    !heading.includes('b10') ||
    !heading.includes('ultra-hibrido') ||
    !heading.includes('2027') ||
    !heading.includes('reev')
  )
    throw new Error('SPEC_HTML_OFFICIAL_VERSION_YEAR_MISSING');
  const fullPlain = flatten(html);
  // Use durable technical anchors instead of an exact sentence: inline HTML
  // tags may split words in the official publisher's article.
  // Match against the ORIGINAL string so indices still refer to its real
  // Unicode code units. NFD normalization changes offsets when accents exist.
  const headlineMatch = /leapmotor\s+b10\s+ultra[-\s]híbrido\s+2027/iu.exec(fullPlain);
  const headline = headlineMatch?.index ?? -1;
  if (headline < 0) throw new Error('SPEC_HTML_OFFICIAL_HEADLINE_MISSING');
  const technicalMatch = /218\s*cv/giu;
  technicalMatch.lastIndex = headline;
  const technicalAnchor = technicalMatch.exec(fullPlain)?.index ?? -1;
  if (technicalAnchor < 0) throw new Error('SPEC_HTML_OFFICIAL_TECHNICAL_ANCHOR_MISSING');
  const bodyStart = Math.max(headline, technicalAnchor - 2400);
  const plain =
    fullPlain.slice(headline, headline + 180) +
    ' ' +
    fullPlain.slice(bodyStart, technicalAnchor + 32000);
  const proof = plain
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/gu, '')
    .toLowerCase();
  if (
    !/18,8\s*kwh/u.test(proof) ||
    !/240\s*nm/u.test(proof) ||
    !/14,6/u.test(proof) ||
    !/sete\s+airbags/u.test(proof)
  )
    throw new Error('SPEC_HTML_SOURCE_BODY_INCOMPLETE');
  const hash = fingerprint(html);
  return { plain, hash };
}
export async function runOfficialLeapmotorHtmlSpecQa(input: {
  db: Db;
  jobId: string;
  createdAt: string;
  productId: number;
  apiKey: string;
  preflight?: { plain: string; hash: string };
}): Promise<{
  runId: string;
  claims: number;
  newSpecs: number;
  ambiguous: number;
  aliasMatches: number;
  costUsd: number;
}> {
  if (input.productId !== 1237 || !/^[0-9a-f-]{36}$/iu.test(input.jobId) || !input.apiKey?.trim())
    throw new Error('SPEC_HTML_QA_TARGET_INVALID');
  const { data: product, error: productError } = await input.db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', input.productId)
    .maybeSingle();
  if (
    productError ||
    !product ||
    product.brand !== 'Leapmotor' ||
    product.model !== 'B10' ||
    product.version !== 'Ultra-Híbrido' ||
    Number(product.model_year) !== 2027 ||
    product.mmv_id !== '3c69265e-176d-4e2e-bab7-2bb026c6eadf'
  )
    throw new Error('SPEC_HTML_CANONICAL_TARGET_NOT_VERIFIED');
  // The official domain is already sourced by the existing completed Brand run.
  const { data: brandRun, error: brandError } = await input.db
    .from('agent_runs')
    .select('id,status,agent_type,market,brand')
    .eq('id', 'fcbed934-1e98-4a3b-8291-8aedc5ca1e18')
    .maybeSingle();
  if (
    brandError ||
    !brandRun ||
    brandRun.status !== 'COMPLETED' ||
    brandRun.agent_type !== 'BRAND_CONNECTOR' ||
    brandRun.brand !== 'Leapmotor' ||
    brandRun.market !== 'BR'
  )
    throw new Error('SPEC_HTML_BRAND_SOURCE_MISSING');
  const { plain, hash } = input.preflight ?? (await preflightOfficialLeapmotorHtmlSpecQa());
  const { data: rawCatalog, error: catalogError } = await input.db
    .from('specs')
    .select('id,code,type,display_pt,detail_pt,detail,unit')
    .eq('is_active', true)
    .limit(2000);
  if (catalogError || !rawCatalog?.length) throw new Error('SPEC_HTML_CATALOG_UNAVAILABLE');
  const catalog: SupervisedSpecCatalog27[] = rawCatalog.map((x) => ({
    id: String(x.id),
    code: String(x.code),
    label: String(x.display_pt ?? x.detail_pt ?? x.detail ?? ''),
    kind: x.type,
    unit: x.unit ?? null,
  }));
  const { data: rawAliases, error: aliasError } = await input.db
    .from('spec_field_aliases')
    .select('alias,target_spec_id,value_type,locale,source_context_key,status')
    // Canonical aliases learned as GLOBAL must also benefit official OEM
    // HTML, not only the document Inbox and configurator adapter.
    .eq('locale', 'pt-BR')
    .in('source_context_key', ['GLOBAL', 'LEAPMOTOR'])
    .eq('status', 'CONFIRMED')
    .limit(1000);
  if (aliasError) throw new Error('SPEC_HTML_ALIAS_READ_FAILED');
  const byId = new Map(catalog.map((x) => [x.id, x]));
  const aliases: SupervisedSpecAlias27[] = (rawAliases ?? []).flatMap((x) => {
    const spec = byId.get(String(x.target_spec_id));
    return spec && spec.kind === x.value_type
      ? [{ label: String(x.alias), specCode: spec.code, approved: true }]
      : [];
  });
  const extraction = await extractOfficialHtmlSpecClaims({
    sourceText: plain,
    brand: 'Leapmotor',
    model: 'B10',
    version: 'Ultra-Híbrido',
    modelYear: 2027,
    apiKey: input.apiKey,
    onUsage: async (usage) => {
      const { error } = await input.db.from('agent_ai_usage_events').insert({
        job_id: input.jobId,
        agent_type: 'SPEC_INTELLIGENCE',
        market: 'BR',
        brand: 'Leapmotor',
        provider: 'openai',
        model: usage.model,
        input_tokens: usage.inputTokens,
        output_tokens: usage.outputTokens,
        total_tokens: usage.inputTokens + usage.outputTokens,
        web_search_count: 0,
        estimated_cost_usd: usage.costUsd,
        reason: 'OFFICIAL_HTML_SPEC_CLAIMS',
      });
      if (error) throw new Error('SPEC_HTML_TELEMETRY_FAILED');
    },
  });
  const recoveredOrdinals = new Set(
    extraction.claims
      .filter((x) => x.evidenceRecovery === 'VALUE_ANCHORED_REVIEW_ONLY')
      .map((x) => x.ordinal),
  );
  const observations = classifySupervisedSpecClaims27({
    brand: 'Leapmotor',
    model: 'B10',
    version: 'Ultra-Híbrido',
    modelYear: 2027,
    documentSha256: hash,
    claims: extraction.claims.map((x) => ({
      ordinal: x.ordinal,
      page: 1,
      label: x.label,
      rawLabel: x.label,
      kind: x.kind,
      unit: x.unit,
      rawValue: x.rawValue,
    })),
    catalog,
    aliases,
  }).map((o) =>
    recoveredOrdinals.has(o.ordinal)
      ? {
          ...o,
          status: 'SPEC_AMBIGUOUS' as const,
          matchCode: null,
          requiresReview: true,
        }
      : o,
  );
  const byOrdinal = new Map(extraction.claims.map((x) => [x.ordinal, x]));
  const now = new Date().toISOString();
  const findings: AgentRunBundle['findings'] = observations
    .filter((o) => o.requiresReview)
    .map((o) => {
      const id = randomUUID();
      const claim = byOrdinal.get(o.ordinal)!;
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint: o.fingerprint,
          subjectKey: JSON.stringify(['BR', input.productId, 2027, hash, o.ordinal]),
          title: ('Leapmotor B10 Ultra-Híbrido · ' + o.label).slice(0, 500),
          summary:
            o.status === 'SPEC_NEW'
              ? 'Manufacturer equipment concept without confirmed canonical alias.'
              : 'Potential canonical match requires disambiguation.',
          confidence: null,
          requiresReview: true,
          subject: {
            brand: 'Leapmotor',
            model: 'B10',
            officialVersionLabel: 'Ultra-Híbrido',
            productId: 1237,
            modelYear: 2027,
          } as AgentObject,
          proposal: {
            action: o.status,
            reviewOnly: true,
            sourceLabel: o.label,
            rawValue: o.rawValue,
            inputUnit: claim.unit,
            kind: o.kind,
            candidateCodes: [...o.candidateCodes],
          } as AgentObject,
          payload: {
            reasonCode: o.status,
            sourceUrl: OFFICIAL_URL,
            sourceDocumentSha256: hash,
            sourceExcerpt: claim.sourceExcerpt,
            sourceQuality: recoveredOrdinals.has(o.ordinal)
              ? 'VALUE_ANCHORED_REVIEW_REQUIRED'
              : 'SINGLE_OFFICIAL_MY_SPECIFIC_HTML',
            evidenceRecovery: recoveredOrdinals.has(o.ordinal),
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
            sourceType: 'MANUFACTURER',
            sourceUrl: OFFICIAL_URL,
            sourceDomain: 'www.media.stellantis.com',
            title: 'Leapmotor B10 Ultra-Híbrido 2027 official launch',
            excerpt: claim.sourceExcerpt.slice(0, 500),
            evidenceFingerprint: fingerprint(hash + ':' + o.ordinal + ':' + claim.sourceExcerpt),
            metadata: { sourceHash: hash, modelYear: 2027, sourceScope: 'MY_SPECIFIC_HTML' },
            capturedAt: now,
            createdAt: now,
          },
        ],
      };
    });
  const newSpecs = observations.filter((o) => o.status === 'SPEC_NEW').length;
  const ambiguous = observations.filter((o) => o.status === 'SPEC_AMBIGUOUS').length;
  const aliasMatches = observations.filter((o) => o.status === 'MATCHED_ALIAS').length;
  const run: AgentRunBundle['run'] = {
    id: input.jobId,
    agentType: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: 'Leapmotor',
    provider: 'openai',
    runMode: 'OFFICIAL_HTML_MY_SPEC_REVIEW',
    schemaVersion: 'SPEC-OFFICIAL-HTML.1',
    startedAt: input.createdAt,
    completedAt: now,
    input: {
      productId: 1237,
      modelYear: 2027,
      sourceUrl: OFFICIAL_URL,
      sourceSha256: hash,
      brandSourceRunId: brandRun.id,
    },
    summary: {
      claims: observations.length,
      extractedClaims: extraction.claims.length + extraction.rejected.length,
      rejectedClaims: extraction.rejected.length,
      recoveredClaims: recoveredOrdinals.size,
      rejectedReasons: extraction.rejected.reduce<Record<string, number>>((counts, item) => {
        counts[item.reason] = (counts[item.reason] ?? 0) + 1;
        return counts;
      }, {}),
      coverageStatus:
        extraction.rejected.length > 0 || recoveredOrdinals.size > 0
          ? 'PARTIAL_EVIDENCE_REVIEW'
          : 'SOURCE_EVIDENCE_VALIDATED',
      newSpecCandidates: newSpecs,
      ambiguousSpecCandidates: ambiguous,
      approvedAliasMatches: aliasMatches,
      sourceEvidence: extraction.claims.map((x) => ({ ...x })),
      aiCalls: 1,
      estimatedCostUsd: extraction.costUsd,
      canonicalWrites: false,
      productSpecWrites: false,
      noMYInference: true,
    },
    configSnapshot: {
      qaOnly: true,
      sourceAuthority: 'MANUFACTURER',
      sourceKind: 'LIVE_HTML',
      verifiedModelYear: 2027,
    },
    error: null,
    sourceCommitSha: null,
    createdBy: null,
    createdAt: now,
    updatedAt: now,
  };
  await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle({ run, findings });
  return {
    runId: input.jobId,
    claims: observations.length,
    newSpecs,
    ambiguous,
    aliasMatches,
    costUsd: extraction.costUsd,
  };
}
