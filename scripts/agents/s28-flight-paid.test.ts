import { describe, it, expect, vi } from 'vitest';
import { withOpenAiScope } from '@compra-car/adapter-openai';
import { executeFlightReview } from './s28-flight-paid';
import { createHash } from 'node:crypto';
const env = {
  APP_ENV: 'qa',
  SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
  SUPABASE_SERVER_KEY: 'test',
  OPENAI_API_KEY: 'test',
} as NodeJS.ProcessEnv;
const model = 'gpt-4.1-mini-2025-04-14';
const body = JSON.stringify({ model, store: false, max_output_tokens: 800, input: 'test' });
describe('Flight review', () => {
  it.each(['ok', 'no funds', 'gate denied', 'unknown', 'invalid usage', 'no key'])(
    '%s',
    async (scenario) => {
      const steps: string[] = [];
      const finish = vi.fn(async (receipt: Record<string, unknown> | null) => {
        steps.push('finish');
        return receipt ? 'run' : null;
      });
      const reserve = async () => {
        steps.push('reserve');
        if (scenario === 'no funds') throw Error('blocked');
        return body;
      };
      const transport: typeof fetch = async (url, init) => {
        if (String(url).endsWith('/qa_s28_gate_openai_send')) {
          steps.push('gate');
          expect(JSON.parse(String(init?.body))).toMatchObject({
            p_hash: createHash('sha256').update(body).digest('hex'),
            p_job: 'job',
            p_scope: 'BR:TEST',
          });
          return Response.json(scenario === 'gate denied' ? 'OFF' : 'ALLOWED');
        }
        steps.push('provider');
        expect(init?.body).toBe(body);
        if (scenario === 'unknown') throw Error('timeout');
        return Response.json({
          id: 'resp_test_only',
          status: 'completed',
          model,
          usage: {
            input_tokens: 200,
            output_tokens: 10,
            total_tokens: scenario === 'invalid usage' ? 0 : 210,
          },
          output: [{ type: 'message', content: [{ type: 'output_text', text: 'review' }] }],
        });
      };
      await withOpenAiScope({ agent: 'MMV_DISCOVERY', jobId: 'job', target: 'BR:TEST' }, () =>
        executeFlightReview(
          { reserve, finish },
          scenario === 'no key' ? { ...env, OPENAI_API_KEY: '' } : env,
          transport,
        ),
      );
      expect(steps).toEqual(
        scenario === 'no key'
          ? ['finish']
          : scenario === 'no funds'
            ? ['reserve', 'finish']
            : scenario === 'gate denied'
              ? ['reserve', 'gate', 'finish']
              : ['reserve', 'gate', 'provider', 'finish'],
      );
      expect(finish).toHaveBeenCalledWith(
        scenario === 'ok'
          ? expect.objectContaining({ assessment: 'review', input: 200, output: 10 })
          : null,
      );
    },
  );
});
