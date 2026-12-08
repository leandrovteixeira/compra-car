export const normalizeExtractionAnchor = (value: string) =>
  value.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase()
    .replace(/[^a-z0-9]+/gu, ' ').trim();

const normalizeAliasLabel = normalizeExtractionAnchor;

type ExtractionMethod = 'PDF_VERIFIED_TEXT' | 'HTML_CAPTURE';
type Evidence = Readonly<{
  sha256: string;
  url: string;
  locator: string;
}>;

export type SpecExtractionRule27 = Readonly<{
  decisionId: string;
  evidence: Evidence;
  method: ExtractionMethod;
  structure: string;
  anchor: string;
  target: Readonly<{ code: string; kind: 'numeric' | 'binary' | 'scale'; unit: string | null }>;
  transform: 'PT_INTEGER' | 'PRESENCE' | 'SCALE_OPTION' | 'WHEEL_DIAMETER' | 'TIRE_WIDTH';
  option?: string;
}>;

export type SpecExtractionSegment27 = Readonly<{
  evidence: Evidence;
  method: ExtractionMethod;
  structure: string;
  // The capture adapter must verify the selected version and MY before extracting segments.
  identityVerified: boolean;
  availability: 'STANDARD' | 'TECHNICAL_DATA' | 'PACKAGE' | 'UNKNOWN';
  label: string;
  literal: string;
}>;

const validEvidence = (evidence: Evidence) =>
  /^[a-f0-9]{64}$/u.test(evidence.sha256) &&
  URL.canParse(evidence.url) &&
  new URL(evidence.url).protocol === 'https:' &&
  evidence.locator.trim().length > 0;

function readValue(rule: SpecExtractionRule27, literal: string): string | undefined {
  const text = literal.trim();
  switch (rule.transform) {
    case 'PT_INTEGER':
      if (
        rule.target.kind === 'numeric' &&
        rule.target.unit === 'mm' &&
        /^(?:[1-9]\d{0,3}|[1-9]\.\d{3})(?:\s*mm)?$/iu.test(text)
      )
        return text.replace(/\s*mm$/iu, '').replace('.', '');
      break;
    case 'PRESENCE':
      if (
        rule.target.kind === 'binary' &&
        rule.target.unit === null &&
        normalizeAliasLabel(text) === normalizeAliasLabel(rule.anchor)
      )
        return 'present';
      break;
    case 'SCALE_OPTION':
      if (
        rule.target.kind === 'scale' &&
        rule.target.unit === null &&
        rule.option &&
        normalizeAliasLabel(text) === normalizeAliasLabel(rule.anchor)
      )
        return rule.option;
      break;
    case 'WHEEL_DIAMETER':
      if (rule.target.kind === 'numeric' && rule.target.unit === 'inch')
        return /^(?:aro\s+)?(\d{2})\s*(?:"|''|pol\.?)(?=\s|$)/iu.exec(text)?.[1];
      break;
    case 'TIRE_WIDTH':
      if (rule.target.kind === 'numeric' && rule.target.unit === 'mm')
        return /\bpneus?\s+(\d{3})\/\d{2}(?:\s*R\s*\d{2})?(?![\d/])/iu.exec(text)?.[1];
      break;
  }
}

/** Pilot replay. Only trusted, independently captured segments can produce review proposals. */
export function replaySpecExtraction27(
  approvedRules: readonly SpecExtractionRule27[],
  source: SpecExtractionSegment27,
) {
  if (
    !source.identityVerified ||
    !validEvidence(source.evidence) ||
    !['STANDARD', 'TECHNICAL_DATA'].includes(source.availability)
  )
    return [];
  const proposals = approvedRules.flatMap((rule) => {
    if (
      !rule.decisionId.trim() ||
      !validEvidence(rule.evidence) ||
      rule.method !== source.method ||
      rule.structure !== source.structure ||
      !source.structure.trim() ||
      !rule.anchor.trim() ||
      normalizeAliasLabel(rule.anchor) !== normalizeAliasLabel(source.label)
    )
      return [];
    const rawValue = readValue(rule, source.literal);
    return rawValue === undefined
      ? []
      : [
          {
            ...rule.target,
            rawValue,
            extractionDecisionId: rule.decisionId,
            evidence: source.evidence,
            literal: source.literal,
            requiresReview: true as const,
          },
        ];
  });
  const seen = new Set<string>();
  return proposals.filter((proposal) => {
    if (
      seen.has(proposal.code) ||
      proposals.some(
        (other) =>
          other.code === proposal.code &&
          (other.rawValue !== proposal.rawValue ||
            other.kind !== proposal.kind ||
            other.unit !== proposal.unit),
      )
    )
      return false;
    seen.add(proposal.code);
    return true;
  });
}
