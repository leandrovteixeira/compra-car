import { createHash } from 'node:crypto';
import {
  scopedAliasKey,
  type AliasScope,
  type ReviewQueueItem,
} from '@compra-car/core/agent-platform';
import {
  identityKey,
  type ConfiguratorEvidence,
  type ConfiguratorIdentity,
} from './configurator-evidence';
import { semanticKey, type SemanticKind } from './configurator-semantic-rules';
import type { reconcileSemanticCapture } from './configurator-semantic-reconciliation';

type SemanticReport = ReturnType<typeof reconcileSemanticCapture>;
type Review = SemanticReport['review'][number];
type Proposal = Review['proposal'];
type SourceRow = SemanticReport['perMmv'][number]['rows'][number];

export interface ReviewQaSnapshot {
  mmvs: readonly {
    market: string;
    brand: string;
    model: string;
    version: string;
    mmvId: string;
    status: string;
    modelYear: number | null;
    yearStatus: string | null;
    productId: string | null;
    productActive: boolean | null;
  }[];
  identityAliases: readonly {
    market: string;
    brand_key: string;
    model_key: string;
    alias: string;
    mmvId: string;
    status: string;
  }[];
  specs: readonly {
    id: string;
    code: string;
    kind: SemanticKind;
    active: boolean;
    unit: string | null;
    categoryKey: string;
    scaleOption: string | null;
    scaleFamilyId: string | null;
  }[];
  aliases?: readonly {
    alias: string;
    locale: string;
    category_key: string;
    source_context_key: string;
    value_type: string;
  }[];
  gaps: {
    catalogCount: number;
    activeCount: number;
    matches: readonly { code: string; label: string; active: boolean }[];
  };
}
type MmvResolution = {
  key: string;
  mmvId: string | null;
  productId: string | null;
  state: 'RESOLVED' | 'MMV_NOT_FOUND' | 'MMV_AMBIGUOUS' | 'MY_PRODUCT_NOT_CONFIRMED';
};
const deterministic = new Set<Proposal['basis']>(['CODE', 'EXACT', 'CONFIRMED_GLOBAL_ALIAS']);
const sha = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const sameText = (a: string, b: string) => semanticKey(a) === semanticKey(b);

function resolveMmv(identity: ConfiguratorIdentity, qa: ReviewQaSnapshot): MmvResolution {
  const aliasIds = new Set(
    qa.identityAliases
      .filter(
        (alias) =>
          alias.status === 'CONFIRMED' &&
          alias.market === identity.market &&
          sameText(alias.brand_key, identity.brand) &&
          sameText(alias.model_key, identity.model) &&
          sameText(alias.alias, identity.version),
      )
      .map((alias) => alias.mmvId),
  );
  const scoped = qa.mmvs.filter(
    (mmv) =>
      mmv.status === 'ACTIVE' &&
      mmv.market === identity.market &&
      sameText(mmv.brand, identity.brand) &&
      sameText(mmv.model, identity.model) &&
      (sameText(mmv.version, identity.version) || aliasIds.has(mmv.mmvId)),
  );
  const mmvIds = [...new Set(scoped.map((mmv) => mmv.mmvId))];
  const key = identityKey(identity);
  if (mmvIds.length !== 1)
    return {
      key,
      mmvId: null,
      productId: null,
      state: mmvIds.length ? 'MMV_AMBIGUOUS' : 'MMV_NOT_FOUND',
    };
  const products = [
    ...new Set(
      scoped
        .filter(
          (mmv) =>
            mmv.modelYear === identity.modelYear &&
            mmv.yearStatus === 'ACTIVE' &&
            mmv.productActive &&
            mmv.productId,
        )
        .map((mmv) => mmv.productId!),
    ),
  ];
  return {
    key,
    mmvId: mmvIds[0]!,
    productId: products.length === 1 ? products[0]! : null,
    state: products.length === 1 ? 'RESOLVED' : 'MY_PRODUCT_NOT_CONFIRMED',
  };
}

function evidenceKey(evidence: ConfiguratorEvidence) {
  const url = new URL(evidence.sourceUrl);
  if (
    evidence.identityKey !== identityKey(evidence.identity) ||
    url.protocol !== 'https:' ||
    url.username ||
    url.password ||
    !Number.isFinite(Date.parse(evidence.observedAt))
  )
    throw new Error('INVALID_SEMANTIC_EVIDENCE');
  return sha([
    evidence.identityKey,
    evidence.sourceUrl,
    evidence.observedAt,
    evidence.itemLabel,
    evidence.evidenceText,
    evidence.availability,
    evidence.status,
    evidence.navigationPath,
  ]);
}
function proposalKey(proposal: Proposal) {
  return JSON.stringify([
    proposal.basis,
    proposal.spec?.code ?? semanticKey(proposal.label),
    proposal.kind,
    proposal.value,
    proposal.unit,
    proposal.conflict ?? false,
  ]);
}
const unit = (value: string | null | undefined) => {
  const key = value?.toLowerCase().trim();
  return key && ['in', 'inch', 'pol'].includes(key) ? 'in' : (key ?? null);
};
function verifiedSpec(proposal: Proposal, specs: Map<string, ReviewQaSnapshot['specs'][number]>) {
  const spec = proposal.spec && specs.get(proposal.spec.code);
  if (!spec?.active || spec.kind !== proposal.kind || proposal.spec?.kind !== spec.kind) return;
  if (spec.kind === 'binary' && proposal.value !== 'STANDARD') return;
  if (
    spec.kind === 'numeric' &&
    (typeof proposal.value !== 'number' ||
      !Number.isFinite(proposal.value) ||
      !spec.unit ||
      unit(proposal.unit) !== unit(spec.unit))
  )
    return;
  if (
    spec.kind === 'scale' &&
    (typeof proposal.value !== 'string' ||
      !spec.scaleOption ||
      !sameText(spec.scaleOption, proposal.value))
  )
    return;
  return spec;
}

export function prepareSemanticReview(report: SemanticReport, qa: ReviewQaSnapshot) {
  if (
    report.schemaVersion !== 'configurator-semantic-review-v1' ||
    !report.dryRun ||
    report.canonicalWrites !== 0 ||
    !Array.isArray(report.perMmv) ||
    !Array.isArray(report.review)
  )
    throw new Error('INVALID_SEMANTIC_REVIEW_REPORT');
  const specs = new Map(qa.specs.map((spec) => [spec.code, spec]));
  if (specs.size !== qa.specs.length) throw new Error('QA_DUPLICATE_SPEC_CODE');
  const resolutions = new Map(
    report.perMmv.map((mmv) => [mmv.identityKey, resolveMmv(mmv.identity, qa)]),
  );
  if (resolutions.size !== report.perMmv.length) throw new Error('DUPLICATE_CAPTURE_IDENTITY');
  const products = [...resolutions.values()].flatMap((mmv) =>
    mmv.productId ? [mmv.productId] : [],
  );
  const mmvYears = report.perMmv.flatMap((row) => {
    const id = resolutions.get(row.identityKey)?.mmvId;
    return id ? [JSON.stringify([id, row.identity.modelYear])] : [];
  });
  if (new Set(products).size !== products.length || new Set(mmvYears).size !== mmvYears.length)
    throw new Error('CROSS_MMV_PRODUCT_REUSE');

  const references = new Map<
    string,
    Map<string, { row: SourceRow; proposal: Proposal; evidenceId: string }>
  >();
  const perMmv = report.perMmv.map((mmv) => {
    const resolution = resolutions.get(mmv.identityKey)!;
    if (resolution.key !== mmv.identityKey) throw new Error('INVALID_CAPTURE_IDENTITY');
    const byCategory = new Map<string, Set<string>>();
    const exact = new Set<string>();
    const deterministicProposals: {
      specId: string;
      proposal: Proposal;
      rawLabel: string;
      evidence: ConfiguratorEvidence;
    }[] = [];
    const covered = new Set<string>();
    for (const row of mmv.rows) {
      const id = evidenceKey(row.evidence);
      if (row.evidence.identityKey !== mmv.identityKey) throw new Error('CROSS_MMV_EVIDENCE');
      for (const proposal of row.proposals) {
        const spec = verifiedSpec(proposal, specs);
        if (spec && !proposal.conflict) {
          const category = proposal.spec!.category;
          const list = byCategory.get(category) ?? new Set();
          list.add(id);
          byCategory.set(category, list);
          covered.add(id);
          if (deterministic.has(proposal.basis)) {
            exact.add(id);
            deterministicProposals.push({
              specId: spec.id,
              proposal,
              rawLabel: row.rawLabel,
              evidence: row.evidence,
            });
          }
        }
        if (deterministic.has(proposal.basis) && !proposal.conflict && spec) continue;
        const key = proposalKey(proposal);
        const list = references.get(key) ?? new Map();
        if (list.has(id)) throw new Error('DUPLICATE_SOURCE_PROPOSAL');
        list.set(id, { row, proposal, evidenceId: id });
        references.set(key, list);
      }
    }
    return {
      ...resolution,
      identity: mmv.identity,
      manufacturerVersionCode: mmv.manufacturerVersionCode,
      equipment: mmv.rows.length,
      deterministicRows: exact.size,
      deterministicProposals,
      coveredRows: covered.size,
      coveredByCategory: Object.fromEntries(
        [...byCategory].map(([category, rows]) => [category, rows.size]),
      ),
      writeEligible: false,
    };
  });
  const interpretive = new Set(report.ai.eligibleDecisionKeys);
  if (
    new Set(report.review.map((group) => group.key)).size !== report.review.length ||
    report.review.length !== references.size
  )
    throw new Error('SEMANTIC_GROUPS_MISMATCH');
  const cases = report.review.map((group) => {
    const members = references.get(group.key);
    if (
      !members ||
      group.state !== 'PENDING_REVIEW' ||
      proposalKey(group.proposal) !== group.key ||
      group.evidence.length !== members.size ||
      new Set(group.evidence.map(evidenceKey)).size !== members.size ||
      group.evidence.some((evidence) => !members.has(evidenceKey(evidence)))
    )
      throw new Error('SEMANTIC_GROUP_MEMBERSHIP_MISMATCH');
    const proposal = [...members.values()][0]!.proposal;
    const spec = verifiedSpec(proposal, specs);
    const evidence = [...members.values()];
    const versions = new Map<string, typeof evidence>();
    for (const member of evidence) {
      const key = member.row.evidence.identityKey;
      const current = versions.get(key) ?? [];
      current.push(member);
      versions.set(key, current);
    }
    const hasConflict = evidence.some((member) => member.proposal.conflict);
    const canEditValue =
      !spec &&
      evidence.some(
        (member) =>
          member.row.evidence.status === 'OBSERVED' && member.row.evidence.availability === 'STD',
      ) &&
      !/^(pack|kit|pacote)\b/i.test(proposal.label) &&
      proposal.basis !== 'NEW_SPEC_CANDIDATE';
    const individualLinks = [...versions].map(([key, rows]) => ({
      ...resolutions.get(key)!,
      selected: false,
      validSpecId: spec?.id ?? null,
      suggestedValue: {
        kind: proposal.kind ?? null,
        value: proposal.value ?? null,
        unit: proposal.unit ?? null,
        editable: canEditValue,
      },
      conflict: rows.some((member) => member.proposal.conflict),
      evidence: rows.map((member) => ({
        id: member.evidenceId,
        rawLabel: member.row.rawLabel,
        ...member.row.evidence,
      })),
    }));
    const distinctLabels = [
      ...new Map(
        evidence.map((member) => [semanticKey(member.row.rawLabel), member.row.rawLabel]),
      ).values(),
    ];
    const aliasScope: AliasScope | null =
      spec?.kind === 'binary' &&
      spec.categoryKey &&
      proposal.basis === 'SEMANTIC' &&
      !hasConflict &&
      evidence.every((member) => member.row.proposals.length === 1)
        ? {
            kind: 'SPEC_FIELD',
            locale: 'pt-BR',
            categoryKey: spec.categoryKey,
            valueType: 'binary',
            sourceContextKey: 'GLOBAL',
          }
        : null;
    const aliasDrafts = aliasScope
      ? distinctLabels
          .filter(
            (label) =>
              !qa.aliases?.some(
                (alias) =>
                  alias.locale === 'pt-BR' &&
                  alias.source_context_key === 'GLOBAL' &&
                  alias.value_type === 'binary' &&
                  alias.category_key === spec!.categoryKey &&
                  sameText(alias.alias, label),
              ),
          )
          .map((label) => ({
            key: scopedAliasKey(aliasScope, label),
            label,
            scope: aliasScope,
            canonicalSpecId: spec!.id,
            state: 'AWAITING_OPERATOR_APPROVAL',
            selected: false,
          }))
      : [];
    const isInterpretive = interpretive.has(group.key);
    const safety = /seguran|airbag|freio|colis|fadiga|farol|pneu|transito/i.test(
      (proposal.spec?.category ?? '') + ' ' + semanticKey(proposal.label),
    );
    const categoryImpact = safety ? 2 : spec || hasConflict ? 1 : 0;
    const confidence = spec && !hasConflict ? 'TYPED_CATALOG_TARGET' : 'NOT_ESTABLISHED';
    const catalogGap =
      proposal.basis === 'NEW_SPEC_CANDIDATE'
        ? {
            status: qa.gaps.matches.length
              ? 'POSSIBLE_EXISTING_SPEC_REVIEW'
              : 'NO_EQUIVALENT_IN_QA_SEARCH',
            creationAllowed: false,
          }
        : null;
    const first = evidence[0]!.row.evidence;
    const queueItem = {
      caseKind: catalogGap && !qa.gaps.matches.length ? 'SPEC_NEW' : 'SPEC_AMBIGUOUS',
      sourceAgent: 'SPEC_INTELLIGENCE',
      sourceFindingType: proposal.basis,
      businessKey: 'configurator-semantic:' + sha(group.key),
      title: proposal.label,
      shortDescription: proposal.rationale,
      recommendation: 'Revisar a evidência e selecionar o efeito explícito.',
      confidence: null,
      evidenceCount: evidence.length,
      primaryEvidenceUrl: first.sourceUrl,
      evidencePreview: first.evidenceText,
      observedAt: first.observedAt,
      status: 'WAITING',
    } satisfies Omit<ReviewQueueItem, 'caseId' | 'caseVersion' | 'snapshotFingerprint'>;
    return {
      inputKey: group.key,
      queueItem,
      snapshotFingerprint: sha({ group, individualLinks, aliasDrafts }),
      proposal,
      interpretive: isInterpretive,
      categoryImpact,
      conflict: hasConflict,
      confidence,
      distinctMmvs: versions.size,
      aliasDrafts,
      individualLinks,
      catalogGap,
      actions: [
        { label: 'Vincular', effect: 'EXPLICIT_SINGLE_MMV', selectsAll: false },
        { label: 'Aprender', effect: 'GLOBAL_ALIAS_ONLY', selectsAll: false },
        { label: 'Ambos', effect: 'GLOBAL_ALIAS_AND_EXPLICIT_SINGLE_MMV', selectsAll: false },
        { label: 'Rejeitar', effect: 'NO_CANONICAL_CHANGE', selectsAll: false },
      ],
      executable: false,
    };
  });
  if (
    interpretive.size !== report.ai.eligibleDecisionKeys.length ||
    cases.filter((item) => item.interpretive).length !== interpretive.size
  )
    throw new Error('INVALID_INTERPRETIVE_DECISION_KEYS');
  const aliasTargets = new Map<string, Set<string>>();
  for (const item of cases)
    for (const alias of item.aliasDrafts) {
      const targets = aliasTargets.get(alias.key) ?? new Set<string>();
      targets.add(alias.canonicalSpecId);
      aliasTargets.set(alias.key, targets);
    }
  for (const item of cases) {
    let changed = false;
    for (const alias of item.aliasDrafts)
      if ((aliasTargets.get(alias.key)?.size ?? 0) > 1) {
        alias.state = 'ALIAS_CONFLICT';
        changed = true;
      }
    if (changed) item.snapshotFingerprint = sha([item.snapshotFingerprint, item.aliasDrafts]);
  }
  const ranked = cases
    .filter((item) => item.interpretive)
    .sort(
      (a, b) =>
        Number(b.conflict) - Number(a.conflict) ||
        b.categoryImpact - a.categoryImpact ||
        b.distinctMmvs - a.distinctMmvs ||
        b.confidence.localeCompare(a.confidence) ||
        a.queueItem.businessKey.localeCompare(b.queueItem.businessKey),
    );
  return {
    schemaVersion: 'configurator-spec-review-preview-v1',
    dryRun: true,
    writes: 0,
    workerCoverage: 'PARTIAL',
    perMmv,
    cases,
    interpretiveOrder: ranked.map((item, index) => ({
      rank: index + 1,
      businessKey: item.queueItem.businessKey,
    })),
    totals: {
      deterministicRows: perMmv.reduce((sum, mmv) => sum + mmv.deterministicRows, 0),
      coverageRows: perMmv.reduce((sum, mmv) => sum + mmv.coveredRows, 0),
      operatorReviewCards: cases.length,
      interpretationCards: ranked.length,
      resolvedMmvs: products.length,
      conflictedCards: cases.filter((item) => item.conflict).length,
      aliasDrafts: new Set(cases.flatMap((item) => item.aliasDrafts.map((alias) => alias.key)))
        .size,
      individualProposalsWithSpec: cases.reduce(
        (sum, item) => sum + item.individualLinks.filter((link) => link.validSpecId).length,
        0,
      ),
      individualProposalsReady: 0,
      catalogGapCards: cases.filter((item) => item.catalogGap).length,
    },
  };
}

type PreviewCase = ReturnType<typeof prepareSemanticReview>['cases'][number];

/** Simulates the selected effect; never emits a ReviewDecisionCommand or authorizes an actor. */
export function previewSpecReviewSelection(
  item: PreviewCase,
  selection: {
    action: 'Vincular' | 'Aprender' | 'Ambos' | 'Rejeitar';
    mmvKey?: string;
    aliasKey?: string;
  },
) {
  const wantsLink = selection.action === 'Vincular' || selection.action === 'Ambos';
  const wantsAlias = selection.action === 'Aprender' || selection.action === 'Ambos';
  if (wantsLink !== Boolean(selection.mmvKey) || wantsAlias !== Boolean(selection.aliasKey))
    throw new Error('REVIEW_SELECTION_SCOPE_MISMATCH');
  const link = wantsLink
    ? item.individualLinks.find((row) => row.key === selection.mmvKey)
    : undefined;
  if (
    wantsLink &&
    (!link || link.state !== 'RESOLVED' || !link.productId || !link.validSpecId || link.conflict)
  )
    throw new Error('REVIEW_MMV_TARGET_NOT_ELIGIBLE');
  const alias = wantsAlias
    ? item.aliasDrafts.find((row) => row.key === selection.aliasKey)
    : undefined;
  if (wantsAlias && alias?.state !== 'AWAITING_OPERATOR_APPROVAL')
    throw new Error('REVIEW_ALIAS_TARGET_NOT_ELIGIBLE');
  return {
    dryRun: true,
    executable: false,
    requiresAuthenticatedOperatorApproval: true,
    link: link ?? null,
    globalAlias: alias ?? null,
  };
}
