import assert from 'node:assert/strict';
import test from 'node:test';
import { verifyFlightPolicyStartup } from '../s28c-flight-policy-startup.mjs';

const sha = 'a'.repeat(40);
const origin = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
const env = {
  APP_ENV: 'qa',
  SUPABASE_URL: origin,
  NEXT_PUBLIC_SUPABASE_URL: origin,
  SUPABASE_SERVER_KEY: 'local',
  RAILWAY_GIT_COMMIT_SHA: sha,
  QA_FLIGHT_OPERATIONAL_POLICY_WRITES: 'true',
};
const policy = {
  version: 2,
  mode: 'SHADOW',
  paused: false,
  month_usd: 80,
  day_usd: 2,
  agent_day_usd: 0.5,
  global_slots: 2,
  brand_slots: 1,
};

function simulate(revision = policy, enabled = false) {
  return async (url, options) => {
    assert.equal(new URL(url).origin, origin);
    assert.equal(options.method, 'GET');
    return Response.json(
      url.includes('qa_budget_policy') ? [{ enabled }] : revision ? [revision] : [],
    );
  };
}

test('restart accepts effective audited revisions and the rollback read-only mode', async () => {
  assert.deepEqual(await verifyFlightPolicyStartup(env, sha, simulate()), {
    version: 2,
    mode: 'SHADOW',
    paused: false,
  });
  assert.deepEqual(
    await verifyFlightPolicyStartup(
      { ...env, QA_FLIGHT_OPERATIONAL_POLICY_WRITES: 'false' },
      sha,
      simulate({ ...policy, version: 5, mode: 'DISABLED', paused: true }),
    ),
    { version: 5, mode: 'DISABLED', paused: true },
  );
});

test('startup accepts expanded financial revisions stored by the database', async () => {
  const expanded = { ...policy, month_usd: 1500, day_usd: 35, agent_day_usd: 12, global_slots: 5 };
  assert.equal((await verifyFlightPolicyStartup(env, sha, simulate(expanded))).version, 2);
});

test('startup refuses wrong identity, SHA, legacy writes and launch flags before database access', async () => {
  for (const patch of [
    { APP_ENV: 'production' },
    { NEXT_PUBLIC_SUPABASE_URL: 'https://other.supabase.co' },
    { RAILWAY_GIT_COMMIT_SHA: 'b'.repeat(40) },
    { QA_FLIGHT_POLICY_WRITES: 'true' },
    { QA_FLIGHT_RUN_LAUNCHER: 'true' },
  ]) {
    await assert.rejects(
      verifyFlightPolicyStartup({ ...env, ...patch }, sha, () => assert.fail('database access')),
      /QA_(IDENTITY|COMMIT|FLAGS)/u,
    );
  }
});

test('startup fails closed for bad data, missing rows and unavailable reads', async () => {
  for (const mode of ['SUPERVISED', 'AUTONOMOUS']) {
    await assert.rejects(
      verifyFlightPolicyStartup(env, sha, simulate({ ...policy, mode })),
      /QA_GATE_STATE/u,
    );
  }
  await assert.rejects(
    verifyFlightPolicyStartup(env, sha, simulate(policy, true)),
    /QA_GATE_STATE/u,
  );
  await assert.rejects(
    verifyFlightPolicyStartup(env, sha, simulate({ ...policy, day_usd: 81 })),
    /QA_LIMITS/u,
  );
  await assert.rejects(verifyFlightPolicyStartup(env, sha, simulate(null)), /QA_ROW_MISSING/u);
  await assert.rejects(
    verifyFlightPolicyStartup(env, sha, async () => new Response(null, { status: 503 })),
    /QA_READ_FAILED/u,
  );
});
