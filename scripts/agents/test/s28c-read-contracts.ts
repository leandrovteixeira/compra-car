import { readFile } from 'node:fs/promises';
import {
  createFlightControlAdapter,
  createLegacySupabaseClient,
} from '@compra-car/adapter-supabase';

// Read-only QA integration probe. Never imports a provider or invokes a write RPC.
async function main() {
  const envPath = process.argv[2];
  if (!envPath) throw new Error('QA_ENV_FILE_REQUIRED');
  const entries = new Map(
    (await readFile(envPath, 'utf8')).split(/\r?\n/u).flatMap((line) => {
      const match = /^\s*(SUPABASE_URL|SUPABASE_SERVER_KEY)\s*=\s*(.*?)\s*$/u.exec(line);
      return match ? [[match[1]!, match[2]!.replace(/^['"]|['"]$/gu, '')]] : [];
    }),
  );
  const url = entries.get('SUPABASE_URL');
  const serverKey = entries.get('SUPABASE_SERVER_KEY');
  if (url !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' || !serverKey)
    throw new Error('QA_IDENTITY_REQUIRED');
  const adapter = createFlightControlAdapter(createLegacySupabaseClient({ url, serverKey }));
  const [policy, brands, jobs, incidents] = await Promise.all([
    adapter.readPolicy(),
    adapter.readBrands(),
    adapter.readExecutions({
      brand: 'Jeep',
      agent: 'SPEC_INTELLIGENCE',
      status: 'COMPLETED',
      page: 1,
    }),
    adapter.readReplanIncidents(),
  ]);
  if (!policy || policy.mode !== 'DISABLED' || !policy.paused || policy.admission_enabled !== false)
    throw new Error('QA_NOT_PAUSED');
  if (!brands.some((b) => b.key === 'JEEP') || !brands.some((b) => b.key === 'VOLKSWAGEN'))
    throw new Error('QA_BRAND_PROJECTION');
  if (
    jobs.items.some(
      (j) => j.brand !== 'Jeep' || j.agent !== 'SPEC_INTELLIGENCE' || j.status !== 'COMPLETED',
    )
  )
    throw new Error('QA_JOB_FILTER');
  if (new Set(jobs.items.map((j) => j.id)).size !== jobs.items.length)
    throw new Error('QA_DUPLICATE_JOBS');
  const empty = await adapter.readExecutions({ brand: 'S28C_NONEXISTENT_FIXTURE', page: 1 });
  if (empty.total !== 0 || empty.items.length) throw new Error('QA_EMPTY_FILTER');
  console.log(
    JSON.stringify({
      qa: true,
      revision: policy.version,
      mode: policy.mode,
      paused: policy.paused,
      gate: 'OFF',
      brands: brands.length,
      jeepCompletedSpecJobs: jobs.total,
      replanIncidents: incidents.length,
      providerCalls: 0,
      writes: 0,
    }),
  );
}
main().catch(() => {
  console.error('QA_READ_CONTRACT_FAILED');
  process.exitCode = 1;
});
