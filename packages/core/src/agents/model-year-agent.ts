import { vehicleTextComparisonKey as key } from '../admin/vehicle-text-normalization';
import type { CanonicalMmv } from './mmv-apply-contract';
import type {
  CurrentMmvDiscoverySnapshot,
  OfficialProductCandidate,
} from './new-product-check-types';
import type {
  CanonicalMmvModelYear,
  ModelYearFindingDraft,
  ModelYearObservation,
} from './model-year-contract';
import { vehicleBrandComparisonKey } from './vehicle-brand-normalization';

function validYear(value: number | null): value is number {
  return Number.isInteger(value) && value !== null && value >= 2001 && value <= 2100;
}

function versionLabel(candidate: OfficialProductCandidate): string | null {
  const value = candidate.officialVersionLabel ?? candidate.trim;
  return value?.trim() ? value : null;
}

function exactMmvMatches(
  candidate: OfficialProductCandidate,
  mmvs: readonly CanonicalMmv[],
): readonly CanonicalMmv[] {
  if (candidate.resolvedMmvId) {
    return mmvs.filter(
      (mmv) =>
        mmv.status === 'ACTIVE' &&
        mmv.id === candidate.resolvedMmvId &&
        vehicleBrandComparisonKey(mmv.brand) === vehicleBrandComparisonKey(candidate.brand) &&
        key(mmv.model) === key(candidate.model),
    );
  }
  const version = versionLabel(candidate);
  if (!version) {
    return mmvs.filter(
      (mmv) =>
        mmv.status === 'ACTIVE' &&
        vehicleBrandComparisonKey(mmv.brand) === vehicleBrandComparisonKey(candidate.brand) &&
        key(mmv.model) === key(candidate.model) &&
        mmv.officialVersionLabel === null,
    );
  }
  return mmvs.filter(
    (mmv) =>
      mmv.status === 'ACTIVE' &&
      vehicleBrandComparisonKey(mmv.brand) === vehicleBrandComparisonKey(candidate.brand) &&
      key(mmv.model) === key(candidate.model) &&
      mmv.officialVersionLabel !== null &&
      key(mmv.officialVersionLabel) === key(version),
  );
}

function sourceUrls(candidate: OfficialProductCandidate): readonly string[] {
  return [...new Set(candidate.evidence.map((item) => item.url))].sort();
}

export class ModelYearAgent {
  run(input: {
    readonly discovery: CurrentMmvDiscoverySnapshot;
    readonly mmvs: readonly CanonicalMmv[];
    readonly knownYears: readonly CanonicalMmvModelYear[];
  }): {
    readonly observations: readonly ModelYearObservation[];
    readonly findings: readonly ModelYearFindingDraft[];
  } {
    const observations: ModelYearObservation[] = [];
    const findings: ModelYearFindingDraft[] = [];

    for (const candidate of input.discovery.candidates) {
      if (!validYear(candidate.modelYear)) continue;
      const version = versionLabel(candidate);
      const matches = exactMmvMatches(candidate, input.mmvs);
      if (matches.length !== 1) {
        findings.push({
          findingType: matches.length === 0 ? 'POSSIBLE_NEW_MMV' : 'PRODUCT_YEAR_CONFLICT',
          reasonCode: matches.length === 0 ? 'POSSIBLE_NEW_MMV' : 'MODEL_YEAR_CONFLICT',
          mmvId: null,
          title:
            matches.length === 0
              ? `${candidate.brand} ${candidate.model} ${version ?? ''}: versão não encontrada no registry MMV`.trim()
              : `${candidate.brand} ${candidate.model} ${version ?? ''}: mais de um MMV compatível`.trim(),
          summary:
            matches.length === 0
              ? 'O MY foi encontrado, mas a identidade deve ser resolvida primeiro pelo agente de MMV.'
              : 'O MY não pode ser aplicado enquanto a identidade MMV permanecer ambígua.',
          confidence: candidate.confidence,
          requiresReview: true,
          subject: {
            brand: candidate.brand,
            model: candidate.model,
            officialVersionLabel: version,
            modelYear: candidate.modelYear,
          },
          proposal: null,
          payload: {
            reasonCode: matches.length === 0 ? 'POSSIBLE_NEW_MMV' : 'MODEL_YEAR_CONFLICT',
            operatorMessage:
              matches.length === 0
                ? 'Revise primeiro a identidade na fila de MMV.'
                : 'Escolha/corrija o MMV antes de continuar.',
          },
        });
        continue;
      }
      const mmv = matches[0]!;
      const observation: ModelYearObservation = {
        mmvId: mmv.id,
        brand: mmv.brand,
        model: mmv.model,
        officialVersionLabel: mmv.officialVersionLabel ?? '',
        modelYear: candidate.modelYear,
        confidence: candidate.confidence,
        sourceUrls: sourceUrls(candidate),
      };
      observations.push(observation);
      const sameMyKnown = input.knownYears.some(
        (item) => item.mmvId === mmv.id && item.modelYear === candidate.modelYear,
      );
      const isNew = !sameMyKnown;
      findings.push({
        findingType: 'NEW_PRODUCT_YEAR',
        reasonCode: isNew ? 'NEW_MODEL_YEAR' : 'CONFIRMED_MODEL_YEAR',
        mmvId: mmv.id,
        title: `${mmv.brand} ${mmv.model} ${mmv.officialVersionLabel ?? ''} — MY${candidate.modelYear}`,
        summary: isNew
          ? `Novo MY${candidate.modelYear} encontrado.`
          : `MY${candidate.modelYear} confirmado novamente.`,
        confidence: candidate.confidence,
        requiresReview: isNew,
        subject: {
          mmvId: mmv.id,
          brand: mmv.brand,
          model: mmv.model,
          officialVersionLabel: mmv.officialVersionLabel ?? '',
          modelYear: candidate.modelYear,
        },
        proposal: isNew
          ? {
              action: 'STAGE_PRODUCT_YEAR',
              mmvId: mmv.id,
              modelYear: candidate.modelYear,
              status: 'ACTIVE',
            }
          : null,
        payload: {
          reasonCode: isNew ? 'NEW_MODEL_YEAR' : 'CONFIRMED_MODEL_YEAR',
          operatorMessage: isNew
            ? 'MY confirmado. Você pode aplicar agora.'
            : 'Nenhuma ação necessária.',
          sourceCount: observation.sourceUrls.length,
        },
      });
      continue;
    }

    // Rank only evidence-backed MY observations for each resolved MMV.
    // A maximum observed MY is not proof that it is currently on sale.
    const latestByMmv = new Map<string, number>();
    for (const observation of observations) {
      const previous = latestByMmv.get(observation.mmvId);
      if (previous === undefined || observation.modelYear > previous)
        latestByMmv.set(observation.mmvId, observation.modelYear);
    }
    const annotated = findings.map((finding) => {
      const mmvId = finding.mmvId;
      const year = typeof finding.subject.modelYear === 'number' ? finding.subject.modelYear : null;
      const latest = mmvId ? latestByMmv.get(mmvId) : undefined;
      if (latest === undefined || year === null) return finding;
      return {
        ...finding,
        payload: {
          ...finding.payload,
          latestObservedModelYear: latest,
          isLatestObservedModelYear: year === latest,
          commercialAvailability: 'UNVERIFIED',
          commercialAvailabilityReason:
            'O maior MY confirmado neste run não comprova disponibilidade comercial atual.',
        },
      };
    });
    return { observations, findings: annotated };
  }
}
