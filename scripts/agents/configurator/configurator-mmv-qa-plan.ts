import { readFile, writeFile } from 'node:fs/promises';
import { parseCompleteCaptureBatch } from './complete-capture-cli';
import { identityKey } from './configurator-evidence';

interface QaIdentitySnapshot {
  brandActive: boolean;
  fipeRows: number;
  predecessorProducts: {
    id?: string;
    version: string;
    model_year: number;
    is_active: boolean;
    mmv_id: string | null;
  }[];
}

const predecessorHints: Readonly<Record<string, string>> = {
  '675CA21': 'Sport 1.3 TGDI AT',
  '675CD21': 'Longitude 1.3 TGDI AT',
  '6751LZ1': 'Blackhawk 2.0 TGDI AT',
  '675CJ01': 'Serie S 1.3 TGDI AT',
};

export function buildCompassIdentityPlan(capture: unknown, snapshot: QaIdentitySnapshot) {
  const { captures } = parseCompleteCaptureBatch(capture);
  const used = new Set<string>();
  return captures.map((item) => {
    const { identity, manufacturerVersionCode: mvs } = item;
    const url = new URL(item.sourceUrl);
    if (
      identity.market !== 'BR' ||
      identity.brand !== 'Jeep' ||
      identity.model !== 'Compass' ||
      identity.modelYear !== 2027 ||
      url.origin !== 'https://www.jeep.com.br' ||
      url.pathname !== '/compass/monte.html' ||
      !item.selectedTrimConfirmed ||
      !item.equipmentRefreshConfirmed ||
      !mvs ||
      !/^[A-Z0-9]{7}$/.test(mvs) ||
      used.has(mvs)
    )
      throw new Error('COMPASS_UNVERIFIED_CAPTURE_IDENTITY');
    used.add(mvs);
    const hint = predecessorHints[mvs];
    const predecessorCandidates = snapshot.predecessorProducts.filter(
      (product) => hint && product.model_year === 2026 && product.version === hint,
    );
    return {
      identity,
      identityKey: identityKey(identity),
      manufacturerVersionCode: mvs,
      sourceUrl: item.sourceUrl,
      observedAt: item.observedAt,
      brandState: snapshot.brandActive ? 'CONFIRMED' : 'PENDING',
      mmvId: null,
      productId: null,
      fipeCode: null,
      canonicalModelYear: null,
      fipeState: snapshot.fipeRows === 0 ? 'QA_SNAPSHOT_EMPTY' : 'OFFICIAL_MATCH_REQUIRED',
      predecessorCandidates,
      proposedWorkflow: predecessorCandidates.length
        ? 'MMV_DISCOVERY_RECONCILE_LEGACY'
        : 'MMV_DISCOVERY_REVIEW_DISTINCT_VERSION',
      subsequentWorkflow: ['FIPE_DISCOVERY', 'PRODUCT_YEAR'],
      eligibleForSpecLink: false,
    };
  });
}

async function main() {
  const [source, snapshot, target] = process.argv.slice(2);
  if (!source || !snapshot || !target) throw new Error('COMPASS_IDENTITY_PLAN_ARGUMENTS_REQUIRED');
  const load = async (file: string) =>
    JSON.parse((await readFile(file, 'utf8')).replace(/^\uFEFF/, ''));
  const plan = buildCompassIdentityPlan(
    await load(source),
    (await load(snapshot)) as QaIdentitySnapshot,
  );
  await writeFile(target, JSON.stringify({ dryRun: true, writes: 0, plan }, null, 2) + '\n', {
    flag: 'wx',
  });
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('/configurator-mmv-qa-plan.ts'))
  void main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
