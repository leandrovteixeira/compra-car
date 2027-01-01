import { readFile } from 'node:fs/promises';
import {
  createLegacySupabaseClient,
  SpecSourceValidityReviewSupabaseAdapter,
} from '@compra-car/adapter-supabase';
async function main() {
  const env = new Map(
    (await readFile(process.argv[2]!, 'utf8')).split(/\r?\n/u).flatMap((line) => {
      const m = /^\s*(SUPABASE_URL|SUPABASE_SERVER_KEY)\s*=\s*(.*?)\s*$/u.exec(line);
      return m ? [[m[1]!, m[2]!.replace(/^['"]|['"]$/gu, '')]] : [];
    }),
  );
  const url = env.get('SUPABASE_URL'),
    serverKey = env.get('SUPABASE_SERVER_KEY');
  if (url !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' || !serverKey)
    throw Error('QA_IDENTITY_REQUIRED');
  const adapter = new SpecSourceValidityReviewSupabaseAdapter(
    createLegacySupabaseClient({ url, serverKey }),
  );
  const [sources, cases] = await Promise.all([
    adapter.listForInbox(),
    adapter.listAppliedCanonicalCases(),
  ]);
  const ford = sources.filter(
    (s) => s.productId !== null && s.productId >= 1279 && s.productId <= 1287,
  );
  if (
    ford.length !== 9 ||
    ford.some(
      (s) =>
        s.sourceStatus !== 'VERIFIED' || s.status !== 'APPROVED' || s.canDecide || !s.document.url,
    )
  )
    throw Error('FORD_SOURCE_PROJECTION_FAILED');
  if (new Set(cases.data.map((c) => c.source_ref)).size !== cases.data.length)
    throw Error('DUPLICATE_APPLICATION_CASES');
  const my = [
    '5b032dae-3b78-4686-bce2-9795481f09ec',
    '5cff7946-9f6d-4b82-951b-7738089ec9b2',
    'db6c5d36-d726-46f0-905d-a585261b9611',
    '9e2784bf-b187-49af-83f8-890da719caa8',
    'aa7638a0-42b5-4771-a2f2-562612303f6e',
    '04dac333-4e7a-40b3-a9cc-0553fecd63a5',
    'f2e748c9-22f8-4b71-aaa6-f8cbd742d1f0',
    '897dc407-b9b2-4ab0-a05e-2d5f85394726',
    '8b3ca826-36ed-4f6f-8aa9-6c44f3c17aa2',
  ];
  if (my.some((id) => !cases.data.some((c) => c.source_ref === id && c.status === 'APPROVED')))
    throw Error('FORD_MY_RECEIPTS_NOT_VISIBLE');
  console.log(
    JSON.stringify({
      qa: true,
      verifiedFordSources: ford.length,
      appliedMyCases: my.length,
      canonicalCases: cases.data.length,
      writes: 0,
      providerCalls: 0,
    }),
  );
}
main().catch((error: unknown) => {
  console.error(
    error instanceof Error && /^[A-Z][A-Z0-9_]+$/u.test(error.message)
      ? error.message
      : 'FORD_READ_CONTRACT_FAILED',
  );
  process.exitCode = 1;
});
