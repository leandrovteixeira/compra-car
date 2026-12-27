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
  const response = await fetch(`${url}/rest/v1/rpc/qa_mmv_resolution_concurrency_probe`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ p_actor: actor_id }),
  });
  if (!response.ok) throw Error(`QA_PROBE_HTTP_${response.status}`);
  return response.json();
}
const first = probe();
await new Promise((resolve) => setTimeout(resolve, 1000));
const second = probe();
const sessions = await Promise.all([first, second]);
if (
  !sessions.some((s) => s.result === 'BLOCKED_CONCURRENT_DECISION') ||
  !sessions.some((s) => s.result === 'CONTROLLED_DECISION_ROLLED_BACK') ||
  sessions.some((s) => s.committed !== false)
)
  throw Error('CONCURRENT_ASSERTION_FAILED');
const result = {
  result: 'PASS',
  controlledHomologation: true,
  committed: false,
  evidence: 'NOT DOCUMENTARY CERTIFICATION',
  sessions,
};
writeFileSync(
  'docs/agents/mmv-resolution-ux-concurrency.json',
  JSON.stringify(result, null, 2) + '\n',
);
console.log(
  'PASS: overlapping independent HTTPS requests; one decision rolled back, peer blocked; no decision persisted.',
);
