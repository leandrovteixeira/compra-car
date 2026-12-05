import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { canonicalAgentJson, type AgentRunBundle } from '@compra-car/core/agent-platform';
import { mapMmvRunToPlatform, type NewProductCheckResult } from '@compra-car/core/agents';
import { buildCompassIdentityPlan } from './configurator-mmv-qa-plan';
import { parseCompleteCaptureBatch } from './complete-capture-cli';
import { planCompassReview, type OpenCompassCase } from './compass-mmv-review';

const pressUrl =
  'https://www.media.stellantis.com/br-pt/jeep/press/jeep-compass-2027-estreia-motorizacao-mhev-de-48v-amplia-eficiencia-e-reforca-tecnologia-seguranca-e-vocacao-4x4';
const versions = {
  '675CA21': ['SPORT FLEX', 'TurboFlex T270', 'ICE', null, 'AT6'],
  '675CD21': ['LONGITUDE FLEX', 'TurboFlex T270', 'ICE', null, 'AT6'],
  '6751LZ1': ['BLACKHAWK HURRICANE FLEX', 'Hurricane TurboFlex 272 cv', 'ICE', '4x4', 'AT9'],
  '675CD01': ['LONGITUDE NIGHT EAGLE MHEV', 'TurboFlex MHEV 48 V', 'MHEV', '4x2', 'AT6'],
  '675CJ01': ['SERIE S MHEV', 'TurboFlex MHEV 48 V', 'MHEV', '4x2', 'AT6'],
} as const;

type Snapshot = Parameters<typeof buildCompassIdentityPlan>[1];

function snapshotUuid(value: unknown) {
  const hex = createHash('sha256').update(canonicalAgentJson(value)).digest('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-8${hex.slice(13, 16)}-8${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

export function buildCompassMmvDiscovery(capture: unknown, snapshot: Snapshot): AgentRunBundle {
  const batch = parseCompleteCaptureBatch(capture);
  const captures = [...batch.captures].sort((a, b) =>
    String(a.manufacturerVersionCode).localeCompare(String(b.manufacturerVersionCode)),
  );
  const predecessorProducts = [...snapshot.predecessorProducts].sort((a, b) =>
    canonicalAgentJson(a).localeCompare(canonicalAgentJson(b)),
  );
  const identities = buildCompassIdentityPlan(
    { ...batch, captures },
    { ...snapshot, predecessorProducts },
  );
  if (captures.length !== Object.keys(versions).length || !snapshot.brandActive)
    throw new Error('COMPASS_MMV_BATCH_INELIGIBLE');

  const findings: NewProductCheckResult['findings'] = captures.map((row, index) => {
    const planned = identities[index]!;
    const mvs = planned.manufacturerVersionCode;
    const configuration = Object.hasOwn(versions, mvs)
      ? versions[mvs as keyof typeof versions]
      : undefined;
    const endpoint = new URL(row.equipmentSourceUrl ?? '');
    if (
      !configuration ||
      row.identity.version !== `COMPASS ${configuration[0]} 2027` ||
      row.selectedTrimConfirmed !== true ||
      row.equipmentRefreshConfirmed !== true ||
      endpoint.origin !== 'https://part-service.k8s.fcalatam.com.br' ||
      endpoint.username ||
      endpoint.password ||
      endpoint.pathname !== '/v2/item' ||
      endpoint.searchParams.getAll('mvsCode').join(',') !== mvs ||
      endpoint.searchParams.getAll('year').join(',') !== '2027' ||
      endpoint.searchParams.getAll('market').join(',') !== 'pt-BR' ||
      !Number.isFinite(Date.parse(row.observedAt))
    )
      throw new Error('COMPASS_MMV_CAPTURE_MISMATCH');

    const [trim, engine, propulsion, drivetrain, transmission] = configuration;
    const observedLabels = row.equipmentLabels.filter(
      (text) =>
        typeof text === 'string' && /^(motor turbo|câmbio automático|model year 2027)/iu.test(text),
    );
    const expectedGears = transmission === 'AT9' ? 9 : 6;
    const gearLabels = observedLabels.filter((text) => /^câmbio automático/iu.test(text));
    const engineLabels = observedLabels.filter((text) => /^motor turbo/iu.test(text));
    if (
      !gearLabels.length ||
      gearLabels.some((text) => !text.includes(` ${expectedGears} marchas`)) ||
      engineLabels.some(
        (text) =>
          /mhev/iu.test(text) !== (propulsion === 'MHEV') ||
          /hurricane/iu.test(text) !== (drivetrain === '4x4'),
      )
    )
      throw new Error('COMPASS_MMV_POWERTRAIN_EVIDENCE_CONFLICT');
    return {
      type: 'AMBIGUOUS',
      reason: planned.predecessorCandidates.length
        ? 'Revisar identidade MY2027 e os dois estados do legado MY2026. A observação não confirma equivalência.'
        : 'Revisar identidade candidata MY2027 sem predecessor legado equivalente confirmado.',
      fingerprint: createHash('sha256')
        .update(`compass-configurator-mmv:v1:BR:Jeep:Compass:${mvs}:2027`)
        .digest('hex'),
      matchedProductIds: [],
      matchedProducts: [],
      matchedMmvIdentities: [],
      matchMode: null,
      variants: [],
      warnings: [],
      candidate: {
        brand: 'Jeep',
        model: 'Compass',
        taxonomy: 'VARIANT',
        officialVersionLabel: row.identity.version,
        trim,
        engineLabel: engine,
        powertrainLabel: engine,
        propulsion,
        engineDisplacement: null,
        transmission,
        drivetrain,
        productionYear: null,
        modelYear: 2027,
        confidence: 0.95,
        evidence: [
          {
            url: row.sourceUrl,
            title: row.identity.version,
            excerpt: row.identity.version,
            evidenceType: 'CONFIGURATOR',
          },
          {
            url: endpoint.href,
            title: `MVS ${mvs} / MY2027`,
            excerpt: observedLabels.join(' · ') || null,
            evidenceType: 'CONFIGURATOR',
          },
          {
            url: pressUrl,
            title: 'Jeep Compass 2027',
            excerpt: [trim, engine, drivetrain].filter(Boolean).join(' · '),
            evidenceType: 'PRESS_RELEASE',
          },
        ],
      },
    };
  });
  const timestamps = captures.map((row) => new Date(row.observedAt).toISOString()).sort();
  const provider = 'configurator-browser-worker';
  const runId = snapshotUuid([
    'compass-mmv-discovery:v1',
    findings,
    identities,
    timestamps,
    predecessorProducts.length,
  ]);
  let entityIndex = 0;
  const bundle = mapMmvRunToPlatform(
    {
      schemaVersion: '20E.1',
      runId,
      brand: 'Jeep',
      market: 'BR',
      startedAt: timestamps[0]!,
      completedAt: timestamps.at(-1)!,
      researchedCandidates: findings.length,
      acceptedCandidates: findings.length,
      modelsDiscovered: 1,
      variantsResolved: findings.length,
      knownProducts: snapshot.predecessorProducts.length,
      canonicalProductRows: snapshot.predecessorProducts.length,
      knownMmvIdentities: 0,
      matchedCandidates: [],
      findings,
      bodyModelProposals: [],
      rejectedCandidates: [],
      rejectedExternalSources: 0,
      researchMetadata: { provider },
    },
    { provider, uuid: () => snapshotUuid([runId, ++entityIndex]) },
  );

  const enriched = bundle.findings.map((entry, index) => {
    const identity = identities[index]!;
    const compassConfigurator = {
      manufacturerVersionCode: identity.manufacturerVersionCode,
      modelYear: identity.identity.modelYear,
      observedAt: captures[index]!.observedAt,
      predecessorCandidates: identity.predecessorCandidates.map((product) => ({
        id: product.id ?? null,
        version: product.version,
        modelYear: product.model_year,
        active: product.is_active,
        mmvId: product.mmv_id,
      })),
      fipeHandoff: 'BLOCKED_PENDING_CANONICAL_MMV_CONFIRMATION',
    };
    return {
      finding: { ...entry.finding, payload: { ...entry.finding.payload, compassConfigurator } },
      evidence: entry.evidence.map((item) => ({
        ...item,
        capturedAt: item.sourceType === 'CONFIGURATOR' ? identity.observedAt : null,
      })),
    };
  });
  return { ...bundle, findings: enriched };
}

async function main() {
  const [source, snapshot, target, queue] = process.argv.slice(2);
  if (!source || !snapshot || !target) throw new Error('COMPASS_MMV_DISCOVERY_ARGUMENTS_REQUIRED');
  const load = async (path: string) =>
    JSON.parse((await readFile(path, 'utf8')).replace(/^\uFEFF/, ''));
  const bundle = buildCompassMmvDiscovery(await load(source), (await load(snapshot)) as Snapshot);
  let reviewPlan: ReturnType<typeof planCompassReview> | null = null;
  if (queue) {
    const current = (await load(queue)) as { capturedAt: string; openCases: OpenCompassCase[] };
    const now = Date.now();
    const capturedAt = Date.parse(current.capturedAt);
    if (
      !Number.isFinite(capturedAt) ||
      capturedAt > now ||
      now - capturedAt > 86400000 ||
      !Array.isArray(current.openCases) ||
      current.openCases.some(
        (item) => typeof item?.caseId !== 'string' || !item.caseId || !item.entry,
      )
    )
      throw new Error('COMPASS_OPEN_QUEUE_SNAPSHOT_INVALID_OR_STALE');
    reviewPlan = planCompassReview(bundle, current.openCases, now);
  }
  await writeFile(
    target,
    JSON.stringify({ dryRun: true, writes: 0, bundle, reviewPlan }, null, 2) + '\n',
    {
      flag: 'wx',
    },
  );
}

if (process.argv[1]?.replaceAll('\\', '/').endsWith('/configurator-compass-mmv-discovery.ts'))
  void main().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : 'COMPASS_MMV_DISCOVERY_FAILED');
    process.exitCode = 1;
  });
