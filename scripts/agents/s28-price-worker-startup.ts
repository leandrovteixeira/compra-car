import assert from 'node:assert/strict';
import { guardedOpenAiFetch } from '@compra-car/adapter-openai';

async function main() {
  const project = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
  const rpc = project + '/rest/v1/rpc/qa_s28_gate_openai_send';
  assert.equal(process.env.APP_ENV, 'qa');
  assert.equal(process.env.SUPABASE_URL, project);
  assert.match(process.env.RAILWAY_GIT_COMMIT_SHA ?? '', /^[a-f0-9]{40}$/u);
  let attempts = 0;
  let off = false;
  const send: typeof fetch = async (input, init) => {
    const url = input instanceof Request ? input.url : String(input);
    if (url !== rpc) {
      attempts++;
      throw Error('QA_STARTUP_PROVIDER_ATTEMPT');
    }
    const response = await fetch(input, init);
    off = response.ok && (await response.clone().json()) === 'OFF';
    return response;
  };
  await assert.rejects(
    guardedOpenAiFetch('DEPLOYMENT_WORKER', send)('https://api.openai.com/v1/responses', {
      method: 'POST',
      body: '{}',
    }),
    { message: 'GLOBAL_AI_GATE_DENIED' },
  );
  assert.ok(off && attempts === 0);
  console.log(
    'QA_GATE_POSTFLIGHT WORKER OFF providerAttempts=0 ' + process.env.RAILWAY_GIT_COMMIT_SHA,
  );
}
main().catch(() => {
  console.error('QA_GATE_POSTFLIGHT_FAILED');
  process.exitCode = 1;
});
