import assert from 'node:assert/strict';
import { guardedOpenAiFetch } from '@compra-car/adapter-openai';

export const staging = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
const expected = {
  DISABLED: 'OFF',
  SHADOW: 'SHADOW',
  SUPERVISED: 'AUTHORIZATION_REQUIRED',
  AUTONOMOUS: 'DISPATCHER_UNAVAILABLE',
};
type Policy = {
  version: number;
  mode: keyof typeof expected;
  paused: boolean;
  enabled: boolean;
  slots: number;
  brandSlots: number;
  month: number;
  day: number;
  agentDay: number;
};

export async function verifyWorker(
  read: () => Promise<Policy>,
  transport: typeof fetch = fetch,
  env: NodeJS.ProcessEnv = process.env,
) {
  assert.equal(env.APP_ENV, 'qa');
  assert.equal(env.SUPABASE_URL, staging);
  assert.match(env.RAILWAY_GIT_COMMIT_SHA ?? '', /^[a-f0-9]{40}$/u);
  const p = await read();
  assert.ok(Number.isSafeInteger(p.version) && p.version > 0 && Object.hasOwn(expected, p.mode));
  assert.ok(
    typeof p.paused === 'boolean' &&
      typeof p.enabled === 'boolean' &&
      p.slots === 1 &&
      p.brandSlots === 1,
  );
  for (const [value, cap] of [
    [p.month, 10],
    [p.day, 1],
    [p.agentDay, 0.5],
  ] as const)
    assert.ok(Number.isFinite(value) && value >= 0 && value <= cap);
  let decision: unknown;
  let attempts = 0;
  const send: typeof fetch = async (input, init) => {
    if (
      String(input) !== staging + '/rest/v1/rpc/qa_s28_gate_openai_send' ||
      init?.method !== 'POST'
    ) {
      attempts++;
      throw Error('QA_STARTUP_PROVIDER_ATTEMPT');
    }
    const response = await transport(input, { ...init, redirect: 'error' });
    if (response.ok) decision = await response.clone().json();
    return response;
  };
  await assert.rejects(
    guardedOpenAiFetch(
      'DEPLOYMENT_WORKER',
      send,
      env,
    )('https://api.openai.com/v1/responses', { method: 'POST', body: '{}' }),
    { message: 'GLOBAL_AI_GATE_DENIED' },
  );
  assert.equal(attempts, 0);
  assert.equal(decision, p.paused ? 'OFF' : expected[p.mode]);
  assert.deepEqual(await read(), p);
  return { decision, mode: p.mode, enabled: p.enabled };
}
