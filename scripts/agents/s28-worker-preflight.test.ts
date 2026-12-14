import { expect, it, vi } from 'vitest';
import { staging, verifyWorker } from './s28-worker-preflight';
const env = {
  APP_ENV: 'qa',
  SUPABASE_URL: staging,
  SUPABASE_SERVER_KEY: 'test',
  RAILWAY_GIT_COMMIT_SHA: 'a'.repeat(40),
};
const policy = {
  version: 1,
  mode: 'SUPERVISED' as const,
  paused: false,
  enabled: false,
  slots: 1,
  brandSlots: 1,
  day: 1,
  month: 10,
  agentDay: 0.5,
};
for (const [paused, decision] of [
  [true, 'OFF'],
  [false, 'AUTHORIZATION_REQUIRED'],
] as const)
  it('starts with a consistent denial ' + decision, async () => {
    const send = vi.fn(async () => Response.json(decision));
    await expect(
      verifyWorker(async () => ({ ...policy, paused }), send, env),
    ).resolves.toMatchObject({ decision });
    expect(send).toHaveBeenCalledTimes(1);
  });
it.each(['ALLOWED', 'COUNT_ALLOWED', 'OFF', 'UNKNOWN', null])(
  'fails closed on %s',
  async (decision) => {
    const send = vi.fn(async () => Response.json(decision));
    await expect(verifyWorker(async () => policy, send, env)).rejects.toThrow();
    expect(send).toHaveBeenCalledTimes(1);
  },
);
it('rejects transport failure, policy drift and oversized limits', async () => {
  await expect(
    verifyWorker(
      async () => policy,
      async () => new Response(null, { status: 503 }),
      env,
    ),
  ).rejects.toThrow();
  let version = 0;
  const deny = async () => Response.json('AUTHORIZATION_REQUIRED');
  await expect(
    verifyWorker(async () => ({ ...policy, version: ++version }), deny, env),
  ).rejects.toThrow();
  await expect(verifyWorker(async () => ({ ...policy, day: 2 }), deny, env)).rejects.toThrow();
});
