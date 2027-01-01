// QA-only validation. Setup/cleanup migrations install/remove the rollback-only probe.
// Pass an existing QA env file path; credentials are used in memory and never printed.
import { readFileSync, writeFileSync } from 'node:fs';
import { parseEnv } from 'node:util';
const env = parseEnv(readFileSync(process.argv[2], 'utf8'));
const url = env.SUPABASE_URL ?? env.NEXT_PUBLIC_SUPABASE_URL;
if (new URL(url).hostname !== 'shfsjyjxmgwnlexmdkcs.supabase.co')
  throw Error('QA_PROJECT_REQUIRED');
const headers = {
  apikey: env.SUPABASE_SERVER_KEY,
  Authorization: `Bearer ${env.SUPABASE_SERVER_KEY}`,
  'Content-Type': 'application/json',
};
const actorResponse = await fetch(
  `${url}/rest/v1/qa_execution_policy_revisions?select=actor_id&order=version.desc&limit=1`,
  { headers },
);
if (!actorResponse.ok) throw Error(`QA_ACTOR_HTTP_${actorResponse.status}`);
const [{ actor_id }] = await actorResponse.json();
async function probe() {
  const response = await fetch(`${url}/rest/v1/rpc/qa_canonical_identity_concurrency_probe`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ p_actor: actor_id }),
  });
  if (!response.ok) {
    const error = await response.json().catch(() => ({}));
    const code =
      typeof error.code === 'string' && /^[A-Z0-9]{5}$/u.test(error.code) ? error.code : 'UNKNOWN';
    throw Error(`QA_PROBE_HTTP_${response.status}_${code}`);
  }
  return response.json();
}
const first = probe();
await new Promise((resolve) => setTimeout(resolve, 500));
const second = probe();
const sessions = await Promise.all([first, second]);
const ordered = [...sessions].sort((a, b) => Date.parse(a.decisionAt) - Date.parse(b.decisionAt));
const [early, late] = ordered;
if (
  sessions.some((s) => s.result !== 'CONCURRENT_COMMIT_ROLLED_BACK' || s.committed !== false) ||
  ![
    early.enteredAt,
    early.decisionAt,
    early.releaseAt,
    late.enteredAt,
    late.decisionAt,
    late.releaseAt,
  ].every((value) => Number.isFinite(Date.parse(value))) ||
  Date.parse(late.enteredAt) >= Date.parse(early.releaseAt) ||
  Date.parse(late.decisionAt) < Date.parse(early.releaseAt)
)
  throw Error('CONCURRENT_ASSERTION_FAILED');
const result = {
  result: 'PASS',
  kind: 'AUTOMATED_CONCURRENCY_REGRESSION',
  visualEvidence: false,
  operationalAcceptance: 'PENDENTE',
  committed: false,
  evidence: 'NOT DOCUMENTARY CERTIFICATION',
  sessions,
};
writeFileSync(
  'docs/agents/canonical-identity-concurrency.json',
  JSON.stringify(result, null, 2) + '\n',
);
console.log(
  'PASS: overlapping HTTPS requests executed both commit paths serially; both rolled back; no visual or operational acceptance claimed.',
);
