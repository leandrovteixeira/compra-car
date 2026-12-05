import { createHash } from 'node:crypto';
import {
  canonicalAgentJson,
  assertAgentUuid,
  type AgentObject,
} from '@compra-car/core/agent-platform';
import type { buildCompassMmvDiscovery } from './configurator-compass-mmv-discovery';
import { mmvDiscoveryIdentityKey, type OfficialProductCandidate } from '@compra-car/core/agents';

type Bundle = ReturnType<typeof buildCompassMmvDiscovery>;
type Entry = Bundle['findings'][number];
export interface OpenCompassCase {
  caseId: string;
  entry: Entry;
}
function snapshotFingerprint(entry: Entry) {
  return createHash('sha256').update(canonicalAgentJson(entry)).digest('hex');
}
function uuid(seed: string) {
  const hex = createHash('sha256').update(seed).digest('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-8${hex.slice(13, 16)}-8${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

/** One reviewed candidate at a time, in the existing s26 individual-review contract.
 * Caller must persist through a future trusted importer; this function grants no write capability.
 */
export function prepareCompassIndividualReview(
  item: ReturnType<typeof planCompassReview>[number],
  approval: {
    snapshotFingerprint: string;
    reasonCode: 'NEW_COMMERCIAL_VARIANT' | 'SAME_LABEL_DISTINCT_POWERTRAIN';
  },
) {
  if (
    !['NEW', 'REUSE'].includes(item.status) ||
    snapshotFingerprint(item.entry) !== item.snapshotFingerprint ||
    approval.snapshotFingerprint !== item.snapshotFingerprint ||
    !['NEW_COMMERCIAL_VARIANT', 'SAME_LABEL_DISTINCT_POWERTRAIN'].includes(approval.reasonCode)
  )
    throw new Error('COMPASS_MANUAL_REVIEW_REQUIRED');
  const { candidate } = identity(item.entry);
  const identityKey = mmvDiscoveryIdentityKey(candidate as unknown as OfficialProductCandidate, {
    includeCommercialPowertrain: approval.reasonCode === 'SAME_LABEL_DISTINCT_POWERTRAIN',
  });
  const fingerprint = createHash('sha256')
    .update(canonicalAgentJson([item.snapshotFingerprint, approval.reasonCode, identityKey]))
    .digest('hex');
  const findingId = uuid(fingerprint);
  return {
    ...item.entry,
    evidence: item.entry.evidence.map((e) => ({ ...e, id: uuid(findingId + e.id), findingId })),
    finding: {
      ...item.entry.finding,
      id: findingId,
      findingType: 'NEW_VERSION' as const,
      // The reviewed revision is distinct from the immutable ambiguous source.
      fingerprint,
      payload: {
        ...item.entry.finding.payload,
        reasonCode: approval.reasonCode,
        sourceSnapshotFingerprint: item.snapshotFingerprint,
        sourceFindingId: item.entry.finding.id,
      },
      proposal: {
        action: 'STAGE_MMV_IDENTITIES',
        market: 'BR',
        reasonCode: approval.reasonCode,
        identities: [
          {
            identityKey,
            brand: 'Jeep',
            model: 'Compass',
            bodyStyle: null,
            officialVersionLabel: candidate.officialVersionLabel,
            powertrainLabel: candidate.powertrainLabel,
            propulsion: candidate.propulsion,
            engineDisplacement: candidate.engineDisplacement,
          },
        ],
      },
    },
  };
}
function object(value: unknown): AgentObject {
  if (!value || typeof value !== 'object' || Array.isArray(value))
    throw new Error('COMPASS_REVIEW_INVALID_EVIDENCE');
  return value as AgentObject;
}
function identity(entry: Entry) {
  const candidate = object(entry.finding.payload.structuredCandidate);
  const source = object(entry.finding.payload.compassConfigurator);
  const mvs = source.manufacturerVersionCode;
  const observedAt = Date.parse(String(source.observedAt));
  if (
    entry.finding.findingType !== 'AMBIGUOUS_MMV' ||
    candidate.brand !== 'Jeep' ||
    candidate.model !== 'Compass' ||
    candidate.modelYear !== 2027 ||
    source.modelYear !== 2027 ||
    typeof mvs !== 'string' ||
    !['675CA21', '675CD21', '6751LZ1', '675CD01', '675CJ01'].includes(mvs) ||
    typeof candidate.officialVersionLabel !== 'string' ||
    !candidate.officialVersionLabel.trim() ||
    typeof candidate.powertrainLabel !== 'string' ||
    !candidate.powertrainLabel.trim() ||
    !['ICE', 'MHEV'].includes(String(candidate.propulsion)) ||
    !['AT6', 'AT9'].includes(String(candidate.transmission)) ||
    ![null, '4x2', '4x4'].includes(candidate.drivetrain as null | string) ||
    candidate.engineDisplacement !== null ||
    !Number.isFinite(observedAt) ||
    entry.evidence.length < 3
  )
    throw new Error('COMPASS_REVIEW_INVALID_EVIDENCE');
  const key = canonicalAgentJson(['BR', 'Jeep', 'Compass', mvs, 2027]);
  const signature = canonicalAgentJson([
    candidate.officialVersionLabel,
    candidate.powertrainLabel,
    candidate.propulsion,
    candidate.engineDisplacement,
    candidate.transmission,
    candidate.drivetrain,
  ]);
  return { key, signature, observedAt, candidate };
}

/** Pure preflight over a trusted server-loaded queue snapshot. Never persists or auto-stages. */
export function planCompassReview(
  bundle: Bundle,
  open: readonly OpenCompassCase[],
  now: number,
  maxAgeMs = 7 * 86400000,
) {
  if (
    bundle.run.agentType !== 'MMV_DISCOVERY' ||
    bundle.run.status !== 'COMPLETED' ||
    !Number.isFinite(now) ||
    !Number.isFinite(maxAgeMs) ||
    maxAgeMs <= 0
  )
    throw new Error('COMPASS_REVIEW_INVALID_RUN');
  const keys = new Set<string>();
  return bundle.findings.map((entry) => {
    const current = identity(entry);
    if (keys.has(current.key)) throw new Error('COMPASS_REVIEW_DUPLICATE_INPUT');
    keys.add(current.key);
    const matches = open.filter((item) => identity(item.entry).key === current.key);
    const status =
      current.observedAt > now || now - current.observedAt > maxAgeMs
        ? 'STALE'
        : matches.length > 1
          ? 'DUPLICATE_OPEN_CASES'
          : matches.some((item) => identity(item.entry).signature !== current.signature)
            ? 'IDENTITY_CONFLICT'
            : matches.some((item) => identity(item.entry).observedAt > current.observedAt)
              ? 'STALE'
              : matches.length
                ? 'REUSE'
                : 'NEW';
    return {
      entry,
      scopeKey: current.key,
      status,
      caseId: matches.length === 1 ? matches[0]!.caseId : null,
      // Includes immutable source content, not just the logical MVS/MY identity.
      snapshotFingerprint: snapshotFingerprint(entry),
    };
  });
}

/** Offline acceptance boundary: no repository, network, credentials or dispatcher side effects. */
export function simulateCompassAcceptance(
  item: ReturnType<typeof planCompassReview>[number],
  approval: { decision: 'ACCEPT' | 'REJECT' | 'DEFER'; snapshotFingerprint: string },
  canonical: {
    id: string;
    status: string;
    market: string;
    brand: string;
    model: string;
    officialVersionLabel: string | null;
    powertrainLabel: string | null;
    propulsion: string | null;
  },
) {
  if (
    !['NEW', 'REUSE'].includes(item.status) ||
    snapshotFingerprint(item.entry) !== item.snapshotFingerprint ||
    approval.decision !== 'ACCEPT' ||
    approval.snapshotFingerprint !== item.snapshotFingerprint
  )
    throw new Error('COMPASS_MANUAL_REVIEW_REQUIRED');
  assertAgentUuid(canonical.id);
  const { candidate } = identity(item.entry);
  if (
    canonical.status !== 'ACTIVE' ||
    canonical.market !== 'BR' ||
    canonical.brand !== 'Jeep' ||
    canonical.model !== 'Compass' ||
    canonical.officialVersionLabel !== candidate.officialVersionLabel ||
    canonical.powertrainLabel !== candidate.powertrainLabel ||
    canonical.propulsion !== candidate.propulsion
  )
    throw new Error('COMPASS_CANONICAL_RECEIPT_MISMATCH');
  return {
    dryRun: true,
    writes: 0,
    mmvId: canonical.id,
    allowPaidMy: false,
    modelYear: 2027,
    sourceFindingId: item.entry.finding.id,
  };
}
