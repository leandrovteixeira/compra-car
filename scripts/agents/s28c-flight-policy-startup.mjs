import { pathToFileURL } from 'node:url';

const origin = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';

function requireCheck(condition, code) {
  if (!condition) throw new Error(code);
}

export async function verifyFlightPolicyStartup(env, expectedSha, request = fetch) {
  requireCheck(
    env.APP_ENV === 'qa' &&
      env.SUPABASE_URL?.replace(/\/$/u, '') === origin &&
      env.NEXT_PUBLIC_SUPABASE_URL?.replace(/\/$/u, '') === origin &&
      env.SUPABASE_SERVER_KEY,
    'QA_IDENTITY',
  );
  requireCheck(
    /^[a-f0-9]{40}$/u.test(expectedSha ?? '') && env.RAILWAY_GIT_COMMIT_SHA === expectedSha,
    'QA_COMMIT',
  );
  const isOff = (flag) => flag === undefined || flag === 'false';
  requireCheck(
    isOff(env.QA_FLIGHT_POLICY_WRITES) &&
      isOff(env.QA_FLIGHT_RUN_LAUNCHER) &&
      (isOff(env.QA_FLIGHT_OPERATIONAL_POLICY_WRITES) ||
        env.QA_FLIGHT_OPERATIONAL_POLICY_WRITES === 'true'),
    'QA_FLAGS',
  );

  async function readOne(query) {
    const response = await request(origin + '/rest/v1/' + query, {
      method: 'GET',
      headers: {
        apikey: env.SUPABASE_SERVER_KEY,
        Authorization: 'Bearer ' + env.SUPABASE_SERVER_KEY,
      },
      signal: AbortSignal.timeout(10_000),
    });
    requireCheck(response.ok, 'QA_READ_FAILED');
    const rows = await response.json();
    requireCheck(Array.isArray(rows) && rows.length === 1, 'QA_ROW_MISSING');
    return rows[0];
  }

  const [policy, admission] = await Promise.all([
    readOne(
      'qa_execution_policy_revisions?select=version,mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots&order=version.desc&limit=1',
    ),
    readOne('qa_budget_policy?select=enabled&singleton=eq.true'),
  ]);
  requireCheck(
    Number.isSafeInteger(policy?.version) &&
      policy.version > 0 &&
      ['DISABLED', 'SHADOW'].includes(policy.mode) &&
      typeof policy.paused === 'boolean' &&
      admission?.enabled === false,
    'QA_GATE_STATE',
  );
  const { month_usd: month, day_usd: day, agent_day_usd: agent } = policy;
  const within = (value, max) => typeof value === 'number' && value >= 0.000001 && value <= max;
  requireCheck(
    within(month, 100) &&
      within(day, 3) &&
      within(agent, 1) &&
      agent <= day &&
      day <= month &&
      Number.isInteger(policy.global_slots) &&
      policy.global_slots >= 1 &&
      policy.global_slots <= 3 &&
      policy.brand_slots === 1,
    'QA_LIMITS',
  );
  return { version: policy.version, mode: policy.mode, paused: policy.paused };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const policy = await verifyFlightPolicyStartup(process.env, process.argv[2]);
    console.log(
      `QA_FLIGHT_START revision=${policy.version} mode=${policy.mode} paused=${policy.paused}`,
    );
  } catch (error) {
    const code = /^QA_[A-Z_]+$/u.test(error?.message ?? '') ? error.message : 'QA_PRECHECK_FAILED';
    console.error('QA_FLIGHT_START_REFUSED ' + code);
    process.exitCode = 1;
  }
}
