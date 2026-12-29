import { createLegacySupabaseClient, readQaWorkerPolicy } from '@compra-car/adapter-supabase';
import { verifyWorker, staging } from './s28-worker-preflight';
import { commercialBrowserExecutable } from './commercial-controlled-browser';
import { refreshCommercialPriceProofs } from '@compra-car/adapter-supabase/commercial-source';
import { commercialPdfText } from './commercial-pdf-text';
import { reassessCommercialReviews } from './commercial-review-postflight';

async function main() {
  console.log(
    'COMMERCIAL_BROWSER_CONFIG',
    JSON.stringify({
      executable: commercialBrowserExecutable(),
      deployAptPackages: process.env.RAILPACK_DEPLOY_APT_PACKAGES ?? null,
    }),
  );
  const db = createLegacySupabaseClient({
    url: staging,
    serverKey: process.env.SUPABASE_SERVER_KEY ?? '',
  });
  const { decision, mode, enabled } = await verifyWorker(() => readQaWorkerPolicy(db));
  console.log(
    'COMMERCIAL_REVIEW_PROOFS',
    JSON.stringify(
      await reassessCommercialReviews(() =>
        refreshCommercialPriceProofs(db, null, commercialPdfText),
      ),
    ),
  );
  console.log(
    'QA_GATE_POSTFLIGHT WORKER ' +
      decision +
      ' providerAttempts=0 mode=' +
      mode +
      ' gate=' +
      enabled +
      ' mmvCredentialConfigured=' +
      Boolean(process.env.OPENAI_MMV_DISCOVERY_API_KEY?.trim()) +
      ' ' +
      process.env.RAILWAY_GIT_COMMIT_SHA,
  );
}
main().catch(() => {
  console.error('QA_GATE_POSTFLIGHT_FAILED');
  process.exitCode = 1;
});
