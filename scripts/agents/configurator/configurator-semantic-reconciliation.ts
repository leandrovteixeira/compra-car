import { documentedEquipmentEquivalence27 } from '@compra-car/core/agents';
import { buildCompleteConfiguratorEquipmentReport } from './configurator-complete-capture';
import { parseCompleteCaptureBatch } from './complete-capture-cli';
import { identityKey, type ConfiguratorEvidence } from './configurator-evidence';
import {
  automotiveComponents,
  knownUnresolved,
  proposedCatalogGap,
  semanticKey,
  type SemanticKind,
} from './configurator-semantic-rules';

export interface SemanticCatalogSpec {
  code: string;
  kind: SemanticKind;
  label: string;
  category: string;
  unit?: string;
  scaleOption?: string;
}
export interface SemanticGlobalAlias {
  label: string;
  code: string;
  locale: string;
  scope: string;
  kind: SemanticKind;
  status: 'CONFIRMED';
}
type Basis =
  | 'CODE'
  | 'EXACT'
  | 'CONFIRMED_GLOBAL_ALIAS'
  | 'SEMANTIC'
  | 'AMBIGUOUS'
  | 'UNRESOLVED'
  | 'NEW_SPEC_CANDIDATE';
interface Proposal {
  basis: Basis;
  label: string;
  rationale: string;
  spec?: SemanticCatalogSpec;
  kind?: SemanticKind;
  value?: number | string;
  unit?: string;
  conflict?: boolean;
}

const normalizeUnit = (value: string) => {
  const key = value.trim().toLowerCase();
  if (['un', 'unidade', 'unidades'].includes(key)) return 'unit';
  if (['in', 'inch', 'pol', 'polegadas', '"', '″'].includes(key)) return 'in';
  return key;
};

function readTypedValue(spec: SemanticCatalogSpec, value?: string): number | string | undefined {
  if (spec.kind === 'binary') return value === undefined ? 'STANDARD' : undefined;
  if (!value) return;
  if (spec.kind === 'scale') {
    if (spec.scaleOption && semanticKey(value) === semanticKey(spec.scaleOption))
      return spec.scaleOption;
    return;
  }
  const match = /^(\d+(?:[,.]\d+)?)\s*(\S.*)$/.exec(value);
  if (!match || !spec.unit) return;
  const quantity = Number(match[1]!.replace(',', '.'));
  if (!Number.isFinite(quantity)) return;
  const originUnit = normalizeUnit(match[2]!);
  const targetUnit = normalizeUnit(spec.unit);
  if (originUnit === targetUnit) return quantity;
  const metric = new Map([
    ['mm', 1],
    ['cm', 10],
    ['m', 1000],
  ]);
  const originFactor = metric.get(originUnit);
  const targetFactor = metric.get(targetUnit);
  if (originFactor && targetFactor) return (quantity * originFactor) / targetFactor;
}

function matchEquipment(
  evidence: ConfiguratorEvidence,
  catalog: readonly SemanticCatalogSpec[],
  aliases: readonly SemanticGlobalAlias[],
): Proposal[] {
  const label = evidence.itemLabel;
  const unresolved = (basis: Basis, rationale: string): Proposal[] => [{ basis, label, rationale }];
  if (
    evidence.status !== 'OBSERVED' ||
    evidence.availability !== 'STD' ||
    /^(?:pack|pacote|kit)\b/i.test(label)
  )
    return unresolved(
      'AMBIGUOUS',
      'Disponibilidade condicional ou pacote. Não atribuir ao equipamento de série.',
    );
  const explicit = /^\[([A-Z0-9_]+)\](?:\s*:\s*(.+))?$/.exec(label);
  const [name, raw] = explicit ? [label, explicit[2]] : label.split(/:\s+(.+)/, 2);
  const equivalent = !explicit && raw===undefined ? documentedEquipmentEquivalence27(name!) : undefined;
  const exact = explicit
    ? catalog.filter((spec) => spec.code === explicit[1])
    : catalog.filter((spec) => semanticKey(spec.label) === semanticKey(name!));
  const aliasCodes = new Set(
    aliases
      .filter(
        (alias) =>
          alias.status === 'CONFIRMED' &&
          alias.locale === 'pt-BR' &&
          alias.scope === 'GLOBAL' &&
          evidence.identity.market === 'BR' &&
          (semanticKey(alias.label) === semanticKey(name!) ||
            (equivalent!==undefined&&alias.kind==='binary'&&
              documentedEquipmentEquivalence27(alias.label)===equivalent)) &&
          catalog.some((spec) => spec.code === alias.code && spec.kind === alias.kind),
      )
      .map((alias) => alias.code),
  );
  const matches = [
    ...new Map(
      [...exact, ...catalog.filter((spec) => aliasCodes.has(spec.code))].map((spec) => [
        spec.code,
        spec,
      ]),
    ).values(),
  ];
  if(equivalent){
    const spec=catalog.find(candidate=>candidate.code===equivalent&&candidate.kind==='binary'&&
      !candidate.unit&&documentedEquipmentEquivalence27(candidate.label)===equivalent);
    if(!spec||matches.some(candidate=>candidate.code!==spec.code))
      return unresolved('AMBIGUOUS','Equivalência textual sem alvo compatível ou em conflito com o catálogo ou alias.');
    if(!matches.length)
      return [{basis:'SEMANTIC',label,kind:'binary',spec,value:'STANDARD',
        rationale:'O nome da função e a sigla explicativa identificam o mesmo equipamento de série.'}];
  }
  if (explicit || matches.length) {
    const candidates =
      matches.length > 1 && !aliasCodes.size && matches.every((spec) => spec.kind === 'scale')
        ? matches.filter((spec) => readTypedValue(spec, raw) !== undefined)
        : matches;
    if (candidates.length !== 1)
      return unresolved('AMBIGUOUS', 'Código, rótulo ou alias sem correspondência única.');
    const spec = candidates[0]!;
    const value = readTypedValue(spec, raw);
    if (value === undefined)
      return unresolved('AMBIGUOUS', 'Falta evidência do valor, da unidade ou da opção de escala.');
    const basis = explicit ? 'CODE' : exact.length ? 'EXACT' : 'CONFIRMED_GLOBAL_ALIAS';
    return [
      {
        basis,
        label,
        spec,
        value,
        kind: spec.kind,
        unit: spec.unit,
        rationale: 'Correspondência única e valor compatível com o tipo canônico.',
      },
    ];
  }
  const components = automotiveComponents(label);
  if (components.length)
    return components.map((component) => {
      const spec = catalog.find(
        (spec) =>
          spec.code === component.code &&
          spec.kind === component.kind &&
          semanticKey(spec.label).includes(component.expected),
      );
      const compatible =
        spec &&
        (component.kind === 'binary' ||
          (component.kind === 'numeric' &&
            typeof component.value === 'number' &&
            !!spec.unit &&
            !!component.unit &&
            normalizeUnit(spec.unit) === normalizeUnit(component.unit)) ||
          (component.kind === 'scale' &&
            !!spec.scaleOption &&
            semanticKey(spec.scaleOption) === semanticKey(String(component.value))));
      return {
        basis: compatible ? 'SEMANTIC' : 'UNRESOLVED',
        label: component.key,
        kind: component.kind,
        value: component.value,
        unit: component.unit,
        spec: compatible ? spec : undefined,
        rationale: compatible
          ? 'Equivalência automotiva explícita com código, tipo e valor ou opção verificados no catálogo.'
          : 'Componente preservado para revisão. A evidência ou o catálogo não confirma o código correspondente.',
      };
    });
  const ambiguity = knownUnresolved(label);
  if (ambiguity) return unresolved('AMBIGUOUS', ambiguity);
  const gap = proposedCatalogGap(
    label,
    catalog.map((spec) => spec.label),
  );
  if (gap && !catalog.some((spec) => semanticKey(spec.label) === semanticKey(gap)))
    return [
      {
        basis: 'NEW_SPEC_CANDIDATE',
        label: gap,
        rationale:
          'Função explícita com lacuna identificada na leitura do catálogo. Confirmar ausência antes de criar.',
      },
    ];
  return unresolved('UNRESOLVED', 'Sem regra semântica ou equivalência de catálogo demonstrada.');
}

const deterministic = new Set<Basis>(['CODE', 'EXACT', 'CONFIRMED_GLOBAL_ALIAS']);
const decisionOptions = ['Vincular', 'Aprender', 'Ambos', 'Rejeitar'] as const;

export function reconcileSemanticCapture(
  captureJson: unknown,
  catalog: readonly SemanticCatalogSpec[],
  aliases: readonly SemanticGlobalAlias[],
) {
  const batch = parseCompleteCaptureBatch(captureJson);
  if (new Set(catalog.map((spec) => spec.code)).size !== catalog.length)
    throw new Error('SEMANTIC_CATALOG_DUPLICATE_CODE');
  const decisions = new Map<
    string,
    { proposal: Proposal; sourceLabels: Set<string>; evidence: ConfiguratorEvidence[] }
  >();
  const perMmv = batch.captures.map((capture) => {
    if (capture.identity.modelYear === null) throw new Error('SEMANTIC_CAPTURE_MY_REQUIRED');
    const source = buildCompleteConfiguratorEquipmentReport(capture);
    const rows = source.normalizedObservations.map((evidence) => ({
      evidence,
      rawLabel:
        capture.equipmentLabels.find((label) => label.trim() === evidence.itemLabel) ??
        evidence.evidenceText,
      proposals: matchEquipment(evidence, catalog, aliases),
    }));
    const proposals = rows.flatMap((row) => row.proposals);
    const bySpec = new Map<string, Proposal[]>();
    for (const proposal of proposals) {
      if (!proposal.spec) continue;
      const spec = proposal.spec;
      const key =
        spec.kind === 'scale'
          ? 'scale:' + spec.category + ':' + semanticKey(spec.label)
          : spec.code;
      const list = bySpec.get(key) ?? [];
      list.push(proposal);
      bySpec.set(key, list);
    }
    for (const list of bySpec.values()) {
      if (
        new Set(list.map((proposal) => JSON.stringify([proposal.spec?.code, proposal.value])))
          .size > 1
      )
        for (const proposal of list) proposal.conflict = true;
    }
    const versionDecisions = new Set<string>();
    for (const row of rows)
      for (const proposal of row.proposals) {
        if (deterministic.has(proposal.basis) && !proposal.conflict) continue;
        const key = JSON.stringify([
          proposal.basis,
          proposal.spec?.code ?? semanticKey(proposal.label),
          proposal.kind,
          proposal.value,
          proposal.unit,
          proposal.conflict ?? false,
        ]);
        const decision = decisions.get(key) ?? {
          proposal,
          sourceLabels: new Set<string>(),
          evidence: [],
        };
        decision.sourceLabels.add(row.evidence.itemLabel);
        decision.evidence.push(row.evidence);
        decisions.set(key, decision);
        versionDecisions.add(key);
      }
    const includes = (basis: Basis) =>
      rows.filter((row) => row.proposals.some((proposal) => proposal.basis === basis)).length;
    const covered = rows.filter((row) =>
      row.proposals.some((proposal) => proposal.spec && !proposal.conflict),
    ).length;
    const conflicts = rows.filter((row) =>
      row.proposals.some((proposal) => proposal.conflict),
    ).length;
    return {
      identity: capture.identity,
      identityKey: identityKey(capture.identity),
      manufacturerVersionCode: capture.manufacturerVersionCode,
      canonicalProductId: null,
      equipmentSourceUrl: capture.equipmentSourceUrl,
      equipment: rows.length,
      sourceLines: source.sourceCount,
      deterministic: rows.filter((row) =>
        row.proposals.some((proposal) => deterministic.has(proposal.basis) && !proposal.conflict),
      ).length,
      aliasesReused: includes('CONFIRMED_GLOBAL_ALIAS'),
      semantic: rows.filter((row) =>
        row.proposals.some((proposal) => proposal.basis === 'SEMANTIC' && !proposal.conflict),
      ).length,
      compounds: rows.filter((row) => row.proposals.length > 1).length,
      ambiguous: includes('AMBIGUOUS'),
      unresolved: includes('UNRESOLVED'),
      newSpecCandidates: includes('NEW_SPEC_CANDIDATE'),
      conflictingRows: conflicts,
      coveredRows: covered,
      completeMatchRows: rows.filter((row) =>
        row.proposals.every((proposal) => proposal.spec && !proposal.conflict),
      ).length,
      catalogCoveragePercent: rows.length ? Math.round((10000 * covered) / rows.length) / 100 : 0,
      reviewProposalOccurrences: rows.reduce(
        (sum, row) =>
          sum + row.proposals.filter((p) => !deterministic.has(p.basis) || p.conflict).length,
        0,
      ),
      operatorDecisions: versionDecisions.size,
      rows,
    };
  });
  const review = [...decisions.entries()].map(([key, value]) => ({
    key,
    ...value,
    sourceLabels: [...value.sourceLabels],
    options: decisionOptions,
    state: 'PENDING_REVIEW',
  }));
  const total = (
    field:
      | 'equipment'
      | 'deterministic'
      | 'aliasesReused'
      | 'semantic'
      | 'compounds'
      | 'ambiguous'
      | 'unresolved'
      | 'newSpecCandidates'
      | 'conflictingRows'
      | 'coveredRows'
      | 'completeMatchRows'
      | 'reviewProposalOccurrences',
  ) => perMmv.reduce((n, mmv) => n + mmv[field], 0);
  const equipment = total('equipment');
  const coveredRows = total('coveredRows');
  return {
    schemaVersion: 'configurator-semantic-review-v1',
    dryRun: true,
    canonicalWrites: 0,
    workerCoverage: 'PARTIAL',
    totals: {
      equipment,
      deterministic: total('deterministic'),
      aliasesReused: total('aliasesReused'),
      semantic: total('semantic'),
      compounds: total('compounds'),
      ambiguous: total('ambiguous'),
      unresolved: total('unresolved'),
      newSpecCandidates: total('newSpecCandidates'),
      conflictingRows: total('conflictingRows'),
      coveredRows,
      completeMatchRows: total('completeMatchRows'),
      catalogCoveragePercent: equipment ? Math.round((10000 * coveredRows) / equipment) / 100 : 0,
      reviewProposalOccurrences: total('reviewProposalOccurrences'),
      operatorDecisions: review.length,
      unresolvedMmvCount: perMmv.length,
    },
    ai: {
      status: 'PENDING',
      calls: 0,
      reason: 'NO_PAID_PROVIDER_CONFIGURED',
      estimatedSpendUsd: 0,
      maxSpendUsd: 2,
      eligibleDecisionKeys: review
        .filter(
          (item) =>
            ['AMBIGUOUS', 'UNRESOLVED'].includes(item.proposal.basis) || item.proposal.conflict,
        )
        .map((item) => item.key),
    },
    perMmv,
    review,
  };
}
