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
      ['DISABLED', 'SHADOW', 'SUPERVISED', 'AUTONOMOUS'].includes(policy.mode) &&
      typeof policy.paused === 'boolean' &&
      typeof admission?.enabled === 'boolean',
    'QA_GATE_STATE',
  );
  const { month_usd: month, day_usd: day, agent_day_usd: agent } = policy;
  // The database constraint supplies the administrative ceilings for persisted rows.
  const positiveMoney = (value) => Number.isFinite(value) && value >= 0.000001;
  requireCheck(
    positiveMoney(month) &&
      positiveMoney(day) &&
      positiveMoney(agent) &&
      agent <= day &&
      day <= month &&
      month <= 10 &&
      day <= 1 &&
      agent <= 0.5 &&
      Number.isSafeInteger(policy.global_slots) &&
      policy.global_slots === 1 &&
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
