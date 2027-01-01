/** QA-only operator PDF intake: one uploaded document => one Spec Agent review run.
 * No autoapproval, canonical value write or MY derivation from filenames.
 */
import { createHash, randomUUID } from 'node:crypto';
import type { SpecExtractionRule27 } from '@compra-car/core/agents';
import { replayVerifiedExcerpt } from './spec-extraction-replay';
import { readVehicleHeightLiteral27 } from '@compra-car/core/spec-extraction-review';
import {
  extractManufacturerPdfClaims27,
  type ExtractedManufacturerClaim,
} from '@compra-car/adapter-openai';
import {
  classifySupervisedSpecClaims27,
  type SupervisedSpecCatalog27,
  type SupervisedSpecAlias27,
} from '@compra-car/core/agents';
import type { AgentRunBundle, AgentObject } from '@compra-car/core/agent-platform';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { AgentPlatformSupabaseAdapter } from '@compra-car/adapter-supabase';
type Db = ReturnType<typeof createLegacySupabaseClient>;
type VerifiedClaim = Omit<ExtractedManufacturerClaim, 'ordinal' | 'rawLabel'> & {
  corroboration?: string;
};
type Validation = Readonly<{
  baselineRunId: string;
  pdfUrl: string;
  configuratorUrl: string;
  corrections: readonly VerifiedClaim[];
  additions: readonly VerifiedClaim[];
}>;
export type SpecInboxSource = Readonly<{
  productId: number;
  bucket: string;
  path: string;
  sha256: string;
  fileName: string;
  mimeType: string;
  size: number;
  validation?: Validation;
}>;
type Source = SpecInboxSource;
const sha = (text: string) => createHash('sha256').update(text).digest('hex');
const claimKey = (label: string) =>
  label.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();

export function requiresIndependentPdfHeightEvidence(
  claim: Pick<ExtractedManufacturerClaim, 'label' | 'kind'>,
): boolean {
  return (
    claim.kind === 'numeric' &&
    /^(?:altura(?: total| externa)?(?: do veiculo)?|(?:overall|vehicle) height)(?:\s*\(mm\))?$/u.test(
      claimKey(claim.label),
    )
  );
}

function verifiedHeightMatchesExcerpt(
  claim: Pick<VerifiedClaim, 'unit' | 'rawValue' | 'sourceExcerpt'>,
): boolean {
  if (claim.unit?.trim().toLowerCase() !== 'mm') return false;
  const literal = readVehicleHeightLiteral27(claim.sourceExcerpt);
  const value = claim.rawValue.trim();
  return (
    !!literal &&
    /^(?:\d{3,4}|\d{1,3}(?:\.\d{3})+)$/u.test(value) &&
    literal.replaceAll('.', '') === value.replaceAll('.', '')
  );
}

function officialEvidenceUrl(value: string): URL {
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.username || url.password || url.port || url.hash)
    throw Error('SPEC_INBOX_VALIDATION_SOURCE_INVALID');
  return url;
}

export function mergeVerifiedInboxClaims(
  baseline: readonly ExtractedManufacturerClaim[],
  validation: Pick<Validation, 'corrections' | 'additions'>,
  heldKeys: ReadonlySet<string> = new Set(),
) {
  const rows = [...baseline];
  const corrected = new Set<string>();
  const added = new Set<string>();
  for (const [operation, claims] of [
    ['correct', validation.corrections],
    ['add', validation.additions],
  ] as const) {
    for (const claim of claims) {
      const key = claimKey(claim.label);
      const related = rows.filter((row) => claimKey(row.label) === key);
      const previous = related[0];
      const height = requiresIndependentPdfHeightEvidence(claim);
      if (
        !key ||
        !claim.sourceExcerpt.trim() ||
        !claim.rawValue.trim() ||
        (height && !verifiedHeightMatchesExcerpt(claim)) ||
        (operation === 'correct' &&
          (related.length !== 1 ||
            !previous ||
            (previous.rawValue === claim.rawValue && !heldKeys.has(key)) ||
            corrected.has(key))) ||
        (operation === 'add' && (previous || !claim.corroboration?.trim()))
      )
        throw Error('SPEC_INBOX_VALIDATION_CLAIM_INVALID');
      (operation === 'correct' ? corrected : added).add(key);
      const verified = {
        ...claim,
        rawLabel: claim.label,
        ordinal: previous?.ordinal ?? rows.length + 1,
      };
      if (previous) rows[rows.indexOf(previous)] = verified;
      else rows.push(verified);
    }
  }
  return { claims: rows, corrected, added };
}

async function loadInboxValidation(
  db: Db,
  source: Source,
  validation: Validation,
  sourceUrl: string,
) {
  const pdf = officialEvidenceUrl(validation.pdfUrl);
  const config = officialEvidenceUrl(validation.configuratorUrl);
  if (
    pdf.hostname !== config.hostname ||
    !pdf.pathname.endsWith('.pdf') ||
    !/^[a-f0-9-]{36}$/iu.test(validation.baselineRunId)
  )
    throw Error('SPEC_INBOX_VALIDATION_SOURCE_INVALID');
  const { data: run, error: runError } = await db
    .from('agent_runs')
    .select('input,summary,status,run_mode')
    .eq('id', validation.baselineRunId)
    .single();
  if (
    runError ||
    run?.status !== 'COMPLETED' ||
    run.run_mode !== 'OPERATOR_DOCUMENT_INBOX_REVIEW' ||
    run.input?.productId !== source.productId ||
    run.input?.sourceSha256 !== source.sha256
  )
    throw Error('SPEC_INBOX_VALIDATION_BASELINE_INVALID');
  const { data: rows, error: rowsError } = await db
    .from('agent_findings')
    .select('id,proposal,payload')
    .eq('run_id', validation.baselineRunId)
    .order('subject_key');
  const evidenceOnly = validation.corrections.length === 0 && validation.additions.length === 0;
  const held: ExtractedManufacturerClaim[] = Array.isArray(
    run.summary?.unverifiedVisualMeasurements,
  )
    ? run.summary.unverifiedVisualMeasurements
    : [];
  const expectedCount = run.summary?.reviewFindings;
  if (
    rowsError ||
    !rows?.length ||
    rows.length !== expectedCount ||
    rows.some((row) => row.payload?.sourceUrl !== sourceUrl)
  )
    throw Error('SPEC_INBOX_VALIDATION_BASELINE_INVALID');
  const prior = new Map<string, { id: string; codes: string[] }>();
  const baseline: ExtractedManufacturerClaim[] = rows.map((row, index) => {
    const p = row.proposal;
    const label = String(p.sourceLabel);
    prior.set(claimKey(label), { id: row.id, codes: p.candidateCodes ?? [] });
    return {
      ordinal: index + 1,
      page: Number(p.sourcePage),
      label,
      rawLabel: label,
      kind: p.kind,
      rawValue: String(p.rawValue),
      unit: p.inputUnit ?? null,
      sourceExcerpt: String(row.payload.sourceExcerpt),
    };
  });
  const merged = evidenceOnly
    ? { claims: baseline, corrected: new Set<string>(), added: new Set<string>() }
    : mergeVerifiedInboxClaims(
        [
          ...baseline,
          ...held.map((claim, index) => ({ ...claim, ordinal: baseline.length + index + 1 })),
        ],
        validation,
        new Set(held.map((claim) => claimKey(claim.label))),
      );
  return {
    ...merged,
    prior,
    baselineExtractedClaims: Number(run.summary?.extractedClaims),
    unpersistedAliasMatches: Number(run.summary?.approvedAliasMatches ?? 0),
    year: String(run.summary?.documentYearEvidence),
    version: String(run.summary?.documentIdentityEvidence),
  };
}

function validateSource(s: Source): void {
  if (
    !s ||
    !Number.isSafeInteger(s.productId) ||
    s.productId < 1 ||
    s.bucket !== 'import-engine-documents' ||
    !/^agent-spec-inbox\/[1-9][0-9]*\/[a-f0-9]{64}\.pdf$/u.test(s.path) ||
    s.path.split('/')[1] !== String(s.productId) ||
    !/^[a-f0-9]{64}$/u.test(s.sha256) ||
    !s.path.endsWith('/' + s.sha256 + '.pdf') ||
    !s.fileName ||
    s.fileName.length > 200 ||
    s.mimeType !== 'application/pdf' ||
    !Number.isSafeInteger(s.size) ||
    s.size < 512 ||
    s.size > 12 * 1024 * 1024
  )
    throw Error('SPEC_INBOX_SOURCE_INVALID');
}
export async function runInboxSpecDocument(input: {
  db: Db;
  jobId: string;
  createdAt: string;
  source: Source;
  apiKey: string;
  brand: string;
  market: string;
  maxCostUsd: number;
}): Promise<{ runId: string; extracted: number; reviewFindings: number; costUsd: number }> {
  const { db, source: s } = input;
  validateSource(s);
  if (
    input.market !== 'BR' ||
    !/^[a-f0-9-]{36}$/iu.test(input.jobId) ||
    (!s.validation && !input.apiKey?.trim())
  )
    throw Error('SPEC_INBOX_JOB_INVALID');
  const { data: product, error: productError } = await db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', s.productId)
    .maybeSingle();
  if (
    productError ||
    !product ||
    !product.mmv_id ||
    product.brand !== input.brand ||
    !product.model ||
    !product.version ||
    !Number.isInteger(Number(product.model_year))
  )
    throw Error('SPEC_INBOX_TARGET_NOT_FOUND');
  const downloaded = await db.storage.from(s.bucket).download(s.path);
  if (downloaded.error || !downloaded.data) throw Error('SPEC_INBOX_DOWNLOAD_FAILED');
  const bytes = new Uint8Array(await downloaded.data.arrayBuffer());
  if (
    bytes.length !== s.size ||
    createHash('sha256').update(bytes).digest('hex') !== s.sha256 ||
    Buffer.from(bytes.subarray(0, 4)).toString('ascii') !== '%PDF'
  )
    throw Error('SPEC_INBOX_SOURCE_HASH_MISMATCH');
  const { data: rawCatalog, error: catalogError } = await db
    .from('specs')
    .select('id,code,type,display_pt,detail_pt,detail,unit')
    .eq('is_active', true)
    .limit(2000);
  if (catalogError || !rawCatalog?.length) throw Error('SPEC_INBOX_CATALOG_UNAVAILABLE');
  const catalog: SupervisedSpecCatalog27[] = rawCatalog.map((row) => ({
    id: String(row.id),
    code: String(row.code),
    label: String(row.display_pt ?? row.detail_pt ?? row.detail ?? ''),
    kind: row.type,
    unit: row.unit ?? null,
  }));
  const { data: rawAliases, error: aliasError } = await db
    .from('spec_field_aliases')
    .select('alias,target_spec_id,value_type,locale,source_context_key,status')
    .eq('locale', 'pt-BR')
    .eq('status', 'CONFIRMED')
    .limit(2000);
  if (aliasError) throw Error('SPEC_INBOX_ALIAS_UNAVAILABLE');
  const byId = new Map(catalog.map((x) => [x.id, x]));
  const aliases: SupervisedSpecAlias27[] = (rawAliases ?? []).flatMap((row) => {
    const target = byId.get(String(row.target_spec_id));
    if (
      !target ||
      target.kind !== row.value_type ||
      ![String(product.brand).toUpperCase(), 'GLOBAL'].includes(
        String(row.source_context_key).toUpperCase(),
      )
    )
      return [];
    return [{ label: String(row.alias), specCode: target.code, approved: true }];
  });
  const now = new Date().toISOString();
  const sourceUrl =
    'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/' +
    s.bucket +
    '/' +
    s.path;
  const validation = s.validation
    ? await loadInboxValidation(db, s, s.validation, sourceUrl)
    : null;
  const extracted = validation
    ? {
        claims: validation.claims,
        declaredYearEvidence: validation.year,
        declaredVersionEvidence: validation.version,
        estimatedCostUsd: 0,
      }
    : await extractManufacturerPdfClaims27({
        source: {
          brand: String(product.brand),
          model: String(product.model),
          version: String(product.version),
          modelYear: Number(product.model_year),
          sourceUrl,
          bytes,
          operatorUploaded: true,
        },
        apiKey: input.apiKey,
        maxCostUsd: input.maxCostUsd,
        onUsage: async (usage) => {
          const { error } = await db.from('agent_ai_usage_events').insert({
            job_id: input.jobId,
            agent_type: 'SPEC_INTELLIGENCE',
            market: 'BR',
            brand: input.brand,
            provider: 'openai',
            model: usage.model,
            input_tokens: usage.inputTokens,
            output_tokens: usage.outputTokens,
            total_tokens: usage.inputTokens + usage.outputTokens,
            web_search_count: 0,
            estimated_cost_usd: usage.estimatedCostUsd,
            reason: 'USER_INBOX_PDF_SPEC_CLAIMS',
          });
          if (error) throw Error('SPEC_INBOX_USAGE_WRITE_FAILED');
        },
      });
  const learned = validation
    ? await db
        .from('spec_extraction_rules')
        .select('id,rule,revision')
        .eq('brand', input.brand)
        .eq('method', 'PDF_VERIFIED_TEXT')
        .order('revision', { ascending: false })
    : null;
  if (learned?.error && !['42P01', 'PGRST205'].includes(learned.error.code))
    throw Error('SPEC_EXTRACTION_RULES_UNAVAILABLE');
  const rules = (learned?.data ?? []).map(
    (row) => ({ ...row.rule, decisionId: row.id }) as SpecExtractionRule27,
  );
  const claims = extracted.claims.map((claim) => {
    if (!validation?.corrected.has(claimKey(claim.label))) return claim;
    const [verified] = replayVerifiedExcerpt(rules, {
      method: 'PDF_VERIFIED_TEXT',
      structure: 'operator-verified-pdf',
      sha256: s.sha256,
      url: sourceUrl,
      locator: String(claim.page),
      excerpt: claim.sourceExcerpt,
      standard: true,
    }).filter((x) => x.code === 'DM_0003' && x.kind === claim.kind && x.unit === claim.unit);
    return verified &&
      requiresIndependentPdfHeightEvidence(claim) &&
      verified.rawValue === claim.rawValue.replaceAll('.', '')
      ? { ...claim, rawValue: verified.rawValue }
      : claim;
  });
  const extraction = {
    claims,
    documentYearEvidence: extracted.declaredYearEvidence,
    documentIdentityEvidence: extracted.declaredVersionEvidence,
    changeEvidence: 'Document attested for variant only; MY change monitoring required',
    costUsd: extracted.estimatedCostUsd,
  };
  const observations = classifySupervisedSpecClaims27({
    brand: String(product.brand),
    model: String(product.model),
    version: String(product.version),
    modelYear: Number(product.model_year),
    documentSha256: s.sha256,
    claims: extraction.claims.map((c) => ({
      ordinal: c.ordinal,
      page: c.page,
      label: c.label,
      rawLabel: c.rawLabel,
      kind: c.kind,
      unit: c.unit,
      rawValue: c.rawValue,
    })),
    catalog,
    aliases,
  });
  const evidenceByOrdinal = new Map(extraction.claims.map((c) => [c.ordinal, c]));
  const unverifiedVisualMeasurements = observations.flatMap((observation) => {
    const claim = evidenceByOrdinal.get(observation.ordinal)!;
    const height =
      requiresIndependentPdfHeightEvidence(claim) || observation.candidateCodes.includes('DM_0003');
    const key = claimKey(claim.label);
    const verified =
      validation &&
      (validation.corrected.has(key) || validation.added.has(key)) &&
      verifiedHeightMatchesExcerpt(claim);
    return height && !verified ? [claim] : [];
  });
  const unverifiedOrdinals = new Set(unverifiedVisualMeasurements.map((claim) => claim.ordinal));

  const findings: AgentRunBundle['findings'] = observations
    .filter((o) => {
      if (unverifiedOrdinals.has(o.ordinal)) return false;
      if (!o.requiresReview || !validation) return o.requiresReview;
      const key = claimKey(o.label);
      if (validation.corrected.has(key) || validation.added.has(key)) return true;
      const previous = validation.prior.get(key);
      if (!s.validation?.corrections.length && !s.validation?.additions.length) return false;
      return (
        !!previous &&
        ((o.candidateCodes.length === 1 && !previous.codes.includes(o.candidateCodes[0]!)) ||
          (previous.codes.length > 1 && o.candidateCodes.length === 0))
      );
    })
    .map((o): AgentRunBundle['findings'][number] => {
      const claim = evidenceByOrdinal.get(o.ordinal)!;
      const id = randomUUID();
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint: o.fingerprint,
          subjectKey: JSON.stringify(['BR', s.productId, product.model_year, s.sha256, o.ordinal]),
          title: (String(product.brand) + ' ' + String(product.model) + ' · ' + o.label).slice(
            0,
            500,
          ),
          summary:
            o.status === 'SPEC_NEW'
              ? 'New field candidate from operator document'
              : !o.candidateCodes.length
                ? 'Known field with no supported canonical option'
                : 'Potential canonical match from operator document requires review',
          confidence: null,
          requiresReview: true,
          subject: {
            brand: product.brand,
            model: product.model,
            officialVersionLabel: product.version,
            productId: s.productId,
            modelYear: Number(product.model_year),
          } as AgentObject,
          proposal: {
            action: o.status,
            reviewOnly: true,
            sourceLabel: o.label,
            rawValue: o.rawValue,
            inputUnit: claim.unit,
            kind: o.kind,
            candidateCodes: [...o.candidateCodes],
            sourcePage: claim.page,
          } as AgentObject,
          payload: {
            reasonCode: o.status,
            sourceUrl,
            sourceDocumentSha256: s.sha256,
            ...(validation
              ? {
                  baselineRunId: s.validation!.baselineRunId,
                  baselineFindingId: validation.prior.get(claimKey(o.label))?.id ?? null,
                  officialPdfUrl: s.validation!.pdfUrl,
                  corroboration:
                    s.validation!.additions.find(
                      (added) => claimKey(added.label) === claimKey(o.label),
                    )?.corroboration ?? null,
                  configuratorUrl: validation.added.has(claimKey(o.label))
                    ? s.validation!.configuratorUrl
                    : null,
                }
              : {}),
            sourceExcerpt: claim.sourceExcerpt,
            sourcePage: claim.page,
            extractionVerified: validation?.corrected.has(claimKey(o.label)) === true,
            sourceFileName: s.fileName,
            sourceAuthority: 'OPERATOR_UPLOADED_UNVERIFIED',
            documentedMyEvidence: extraction.documentYearEvidence,
            carryover: 'REVIEW_REQUIRED_NO_AUTO_MY_INFERENCE',
            documentChangeEvidence: extraction.changeEvidence,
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
            sourceType: 'OPERATOR_DOCUMENT',
            sourceUrl,
            sourceDomain: 'shfsjyjxmgwnlexmdkcs.supabase.co',
            title: s.fileName,
            excerpt: claim.sourceExcerpt.slice(0, 500),
            evidenceFingerprint: sha(s.sha256 + ':' + o.ordinal + ':' + claim.sourceExcerpt),
            metadata: {
              sourceSha256: s.sha256,
              sourceBucket: s.bucket,
              sourcePath: s.path,
              page: claim.page,
              modelYear: Number(product.model_year),
              documentModelYearEvidence: extraction.documentYearEvidence,
              sourceScope: 'USER_DOCUMENT_QA_REVIEW_ONLY',
            } as AgentObject,
            capturedAt: now,
            createdAt: now,
          },
          ...(s.validation && validation?.added.has(claimKey(o.label))
            ? [
                {
                  id: randomUUID(),
                  findingId: id,
                  sourceType: 'OFFICIAL_HTML' as const,
                  sourceUrl: s.validation.configuratorUrl,
                  sourceDomain: new URL(s.validation.configuratorUrl).hostname,
                  title: 'Configurador oficial',
                  excerpt: s.validation.additions.find(
                    (a) => claimKey(a.label) === claimKey(o.label),
                  )!.corroboration!,
                  evidenceFingerprint: sha(s.validation.configuratorUrl + ':' + o.ordinal),
                  metadata: {
                    productId: s.productId,
                    modelYear: Number(product.model_year),
                  } as AgentObject,
                  capturedAt: now,
                  createdAt: now,
                },
              ]
            : []),
        ],
      };
    });
  const run: AgentRunBundle['run'] = {
    id: input.jobId,
    agentType: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: String(product.brand),
    provider: validation ? 'deterministic' : 'openai',
    runMode: validation ? 'OPERATOR_DOCUMENT_INBOX_VALIDATION' : 'OPERATOR_DOCUMENT_INBOX_REVIEW',
    schemaVersion: 'SPEC-DOC-INBOX.1',
    startedAt: input.createdAt,
    completedAt: now,
    input: {
      productId: s.productId,
      modelYear: Number(product.model_year),
      sourceSha256: s.sha256,
      sourceBucket: s.bucket,
      sourcePath: s.path,
      sourceFileName: s.fileName,
      ...(s.validation
        ? {
            baselineRunId: s.validation.baselineRunId,
            officialPdfUrl: s.validation.pdfUrl,
            configuratorUrl: s.validation.configuratorUrl,
          }
        : {}),
    },
    summary: {
      extractedClaims: extraction.claims.length,
      reviewFindings: findings.length,
      newSpecCandidates: observations.filter((o) => o.status === 'SPEC_NEW').length,
      ambiguousSpecCandidates: observations.filter((o) => o.status === 'SPEC_AMBIGUOUS').length,
      approvedAliasMatches: observations.filter((o) => o.status === 'MATCHED_ALIAS').length,
      documentIdentityEvidence: extraction.documentIdentityEvidence,
      documentYearEvidence: extraction.documentYearEvidence,
      documentChangeEvidence: extraction.changeEvidence,
      modelYearApplicability: 'CARRYOVER_REVIEW_REQUIRED',
      coverageStatus: 'DOCUMENT_ONLY_NOT_COMPLETE_VEHICLE',
      withCandidates: observations.filter(
        (o) => o.candidateCodes.length > 0 && !unverifiedOrdinals.has(o.ordinal),
      ).length,
      unverifiedVisualMeasurements,
      correctedClaims: validation?.corrected.size ?? 0,
      addedClaims: validation?.added.size ?? 0,
      ...(validation
        ? {
            baselineExtractedClaims: validation.baselineExtractedClaims,
            unpersistedAliasMatches: validation.unpersistedAliasMatches,
          }
        : {}),
      aiCalls: validation ? 0 : 1,
      estimatedCostUsd: extraction.costUsd,
      canonicalWrites: false,
      productSpecWrites: false,
    },
    configSnapshot: {
      qaOnly: true,
      sourceAuthority: 'OPERATOR_UPLOADED_UNVERIFIED',
      sourceKind: 'PDF',
      reviewOnly: true,
    },
    error: null,
    sourceCommitSha: null,
    createdBy: null,
    createdAt: now,
    updatedAt: now,
  };
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle({ run, findings });
  return {
    runId: input.jobId,
    extracted: extraction.claims.length,
    reviewFindings: findings.length,
    costUsd: extraction.costUsd,
  };
}
