import {
  createLegacySupabaseClient,
  fipeInvestigationRepository,
  recordFipeValuations,
} from '@compra-car/adapter-supabase';
import { fipeSearchModelMatches, fipeObservedValuation } from '@compra-car/core/agents';
import { matchesFipeBrand } from './s28f-brand';
import { readFipeJson, runFipePilot } from './fipe-agent-pilot';

/** Secondary-source investigation. Official confirmation is deliberately not asserted. */
export async function runFipeManualInvestigation(
  env: NodeJS.ProcessEnv,
  scope: {
    brand: string;
    mmvId: string;
    code: string;
    originalCode: string;
    operatorOfficialReferences?: readonly Record<string, unknown>[];
  },
  log: (line: string) => void,
) {
  if (
    env.APP_ENV !== 'qa' ||
    env.SUPABASE_URL !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' ||
    !env.SUPABASE_SERVER_KEY
  )
    throw new Error('FIPE_QA_ONLY');
  if (!/^\d{6}-\d$/.test(scope.code)) throw new Error('FIPE_CODE_INVALID');
  const db = createLegacySupabaseClient({
    url: env.SUPABASE_URL,
    serverKey: env.SUPABASE_SERVER_KEY,
  });
  const repository = fipeInvestigationRepository(db);
  const target = await repository.target(scope.mmvId);
  if (target.brand !== scope.brand) throw new Error('FIPE_TARGET_INVALID');
  const budget: { count: number; max: number; retried?: boolean } = { count: 0, max: 12 };
  const result = {
    requests: 0,
    requestRetries: 0,
    candidateCount: 0,
    valuationCount: 0,
    targets: 1,
    outcome: 'TEMPORARILY_UNAVAILABLE',
    reason: 'OFFICIAL_SOURCE_NOT_IMPLEMENTED',
    officialValidated: false,
  };
  try {
    const years = await readFipeJson(
      '/cars/' + scope.code + '/years',
      budget,
      fetch,
      undefined,
      log,
    );
    if (!Array.isArray(years)) throw new Error('FIPE_RESPONSE_UNEXPECTED');
    const known = new Set(await repository.modelYears(target.id));
    const selected = years
      .filter(
        (v): v is { code: string } =>
          v !== null &&
          typeof v === 'object' &&
          typeof v.code === 'string' &&
          /^20\d{2}-\d+$/.test(v.code),
      )
      .sort(
        (a, b) =>
          Number(known.has(Number(b.code.slice(0, 4)))) -
          Number(known.has(Number(a.code.slice(0, 4)))),
      )
      .slice(0, 4);
    for (const year of selected) {
      const path = '/cars/' + scope.code + '/years/' + year.code;
      const raw = await readFipeJson(path, budget, fetch, undefined, log);
      if (!raw || typeof raw !== 'object' || Array.isArray(raw))
        throw new Error('FIPE_RESPONSE_UNEXPECTED');
      const detail = raw as Record<string, unknown>;
      if (
        detail.codeFipe !== scope.code ||
        typeof detail.brand !== 'string' ||
        typeof detail.model !== 'string' ||
        typeof detail.fuel !== 'string' ||
        !Number.isInteger(detail.modelYear)
      )
        throw new Error('FIPE_RESPONSE_UNEXPECTED');
      if (
        !matchesFipeBrand(target.brand, detail.brand) ||
        !fipeSearchModelMatches(target.model, detail.model)
      ) {
        result.reason = 'FIPE_CODE_INCOMPATIBLE_WITH_TARGET';
        continue;
      }
      const electric = /\bbev\d*\b/i.test(target.official_version_label ?? '');
      if (electric && !/^el[eé]trico$/i.test(detail.fuel)) {
        result.reason = 'FIPE_FUEL_INCOMPATIBLE';
        continue;
      }
      await repository.stageCandidate({
        mmv_id: target.id,
        fipe_code: scope.code,
        fipe_model_label: detail.model,
        provider: 'parallelum-v2',
        source_url: 'https://fipe.parallelum.com.br/api/v2' + path,
        match_confidence: 0.55,
        evidence: {
          reasonCode: 'OPERATOR_ASSISTED_SECONDARY_REVIEW',
          originalCode: scope.originalCode,
          requestedCode: scope.code,
          modelYear: detail.modelYear,
          fuel: detail.fuel,
          brandName: detail.brand,
          referencePeriod: detail.referenceMonth,
          rawResponse: detail,
          officialValidated: false,
          commercialVersion: target.official_version_label,
          operatorOfficialReferences: scope.operatorOfficialReferences ?? [],
          modelYearAmbiguous: !known.has(Number(detail.modelYear)),
          reviewRequired: true,
        },
      });
      result.candidateCount++;
      const valuation = fipeObservedValuation(detail);
      if (valuation) {
        await recordFipeValuations(db, [
          {
            fipe_code: scope.code,
            model_year: detail.modelYear,
            fuel_code: String(detail.fuelAcronym ?? ''),
            reference_year: valuation.year,
            reference_month: valuation.month,
            valuation_brl: valuation.amount,
            manufacturer_label: detail.brand,
            fipe_model_label: detail.model,
            source_provider: 'parallelum-v2',
            source_url: 'https://fipe.parallelum.com.br/api/v2' + path,
            raw_payload: detail,
          },
        ]);
        result.valuationCount++;
      }
      result.outcome =
        scope.originalCode.trim() === scope.code ? 'REVIEW_REQUIRED' : 'CORRECTION_SUGGESTED';
      result.reason = 'OFFICIAL_AND_COMMERCIAL_VALIDATION_REQUIRED';
    }
  } catch (error) {
    if (error instanceof Error && error.message === 'FIPE_HTTP_404') {
      // Model-directed search investigates aliases/check-digit mistakes. It never
      // enumerates adjacent codes or changes the operator's original input.
      const recovered = await runFipePilot(
        { ...env, FIPE_PILOT_MAX_REQUESTS: String(Math.min(25, 40 - budget.count)) },
        log,
        { brand: scope.brand, mmvId: scope.mmvId },
      );
      budget.count += recovered.requests;
      result.candidateCount = recovered.candidateCount;
      result.valuationCount = recovered.valuationCount;
      result.outcome = recovered.candidateCount ? 'CORRECTION_SUGGESTED' : 'NOT_FOUND';
      result.reason = recovered.candidateCount
        ? 'MODEL_DIRECTED_ALTERNATIVE_REQUIRES_REVIEW'
        : 'SECONDARY_DISCOVERY_NOT_FOUND_OFFICIAL_UNVERIFIED';
    } else if (
      error instanceof Error &&
      /^FIPE_(HTTP_|NETWORK|REQUEST_TIMEOUT|RATE_LIMITED)/.test(error.message)
    ) {
      result.outcome = 'TEMPORARILY_UNAVAILABLE';
      result.reason = 'FIPE_SOURCE_UNAVAILABLE';
    } else throw error;
  }
  if (
    !result.candidateCount &&
    ['FIPE_CODE_INCOMPATIBLE_WITH_TARGET', 'FIPE_FUEL_INCOMPATIBLE'].includes(result.reason)
  ) {
    const recovered = await runFipePilot(
      { ...env, FIPE_PILOT_MAX_REQUESTS: String(Math.min(25, 40 - budget.count)) },
      log,
      { brand: scope.brand, mmvId: scope.mmvId },
    );
    budget.count += recovered.requests;
    result.candidateCount = recovered.candidateCount;
    result.valuationCount += recovered.valuationCount;
    result.outcome = recovered.candidateCount ? 'CORRECTION_SUGGESTED' : 'NOT_FOUND';
    if (recovered.candidateCount) result.reason = 'MODEL_DIRECTED_ALTERNATIVE_REQUIRES_REVIEW';
  }
  return { ...result, requests: budget.count, requestRetries: budget.retried ? 1 : 0 };
}
