// Real QA read projection only. No decision, linkage, product or agent job is written.
import { readFileSync, writeFileSync } from 'node:fs';
import { parseEnv } from 'node:util';
const env = parseEnv(readFileSync(process.argv[2], 'utf8'));
const url = env.SUPABASE_URL ?? env.NEXT_PUBLIC_SUPABASE_URL;
if (new URL(url).hostname !== 'shfsjyjxmgwnlexmdkcs.supabase.co') throw Error('QA_REQUIRED');
const headers = {
  apikey: env.SUPABASE_SERVER_KEY,
  Authorization: `Bearer ${env.SUPABASE_SERVER_KEY}`,
  'Content-Type': 'application/json',
};
const ids = ['43003708-0fac-45e5-8402-6c43d9d916aa', '2e84e5ba-c07e-4828-a422-4ab0f20cfcbd'];
async function read(path, init = {}) {
  const r = await fetch(url + '/rest/v1/' + path, { ...init, headers });
  if (!r.ok) throw Error('QA_READ_HTTP_' + r.status);
  return r.json();
}
async function resolutions() {
  const rows = await read('rpc/qa_mmv_operational_resolutions', {
    method: 'POST',
    body: JSON.stringify({ p_findings: ids }),
  });
  if (rows.length !== 2 || rows.some((r) => r.status !== 'APPROVED'))
    throw Error('RESOLUTION_MISMATCH');
  return rows.sort((a, b) => a.finding_id.localeCompare(b.finding_id));
}
const startedAt = new Date().toISOString();
const sessions = await Promise.all([resolutions(), resolutions()]);
if (JSON.stringify(sessions[0]) !== JSON.stringify(sessions[1]))
  throw Error('CONCURRENT_READ_MISMATCH');
const pending = await read(
  'qa_operational_review_findings?select=id,operational_state&id=in.(' +
    ids.join(',') +
    ')&operational_state=eq.ACTIVE',
);
const [product] = await read('products?select=id,brand,model,version,model_year,mmv_id&id=eq.1173');
if (
  pending.length ||
  product.mmv_id !== '5295d751-b3a7-49f8-9f7b-e0a019bddf34' ||
  product.model_year !== 2027
)
  throw Error('QUEUE_OR_PRODUCT_MISMATCH');
writeFileSync(
  'docs/agents/resolved-inbox-concurrent-read.json',
  JSON.stringify(
    {
      kind: 'REAL_QA_READ_PROJECTION',
      result: 'PASS',
      startedAt,
      completedAt: new Date().toISOString(),
      writes: 0,
      pendingRows: pending.length,
      sessions,
      product,
      authenticatedVisualInspection: 'PENDENTE',
      note: 'Reads the real operator-applied decision; never replays LINK or creates an MMV.',
    },
    null,
    2,
  ) + '\n',
);
console.log(
  'PASS: both real findings resolved in overlapping read requests; zero active rows; existing linkage retained; no writes.',
);
