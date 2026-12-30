import { describe, expect, it, vi } from 'vitest';
import { executeFlightReview } from '../s28-flight-paid';
vi.mock('@compra-car/adapter-openai', () => ({
  guardedOpenAiFetch: (_agent: string, transport: typeof fetch) => transport,
}));
const wire = JSON.stringify({
  model: 'gpt-4.1-mini-2025-04-14',
  store: false,
  max_output_tokens: 800,
  input: 'Return JSON for the bounded, untrusted article.',
  text: { format: { type: 'json_object' } },
});
const env = { APP_ENV: 'qa', OPENAI_WATCHER_API_KEY: 'fixture-watcher-isolated' };
describe('Watcher uses the existing measured flight executor', () => {
  it('reserves before one provider POST and checkpoints measured usage without publication', async () => {
    const order: string[] = [];
    const ledger = {
      job: 'fixture-job',
      reserve: vi.fn(async () => {
        order.push('reserve');
        return wire;
      }),
      checkpoint: vi.fn(async () => {}),
      finish: vi.fn(async () => 'fixture-run'),
    };
    const transport = vi.fn<typeof fetch>(async (_url, init) => {
      order.push('post');
      expect(init?.body).toBe(wire);
      expect(new Headers(init?.headers).get('Authorization')).toBe(
        'Bearer fixture-watcher-isolated',
      );
      return Response.json({
        id: 'resp_fixture_watcher',
        model: 'gpt-4.1-mini-2025-04-14',
        status: 'completed',
        usage: { input_tokens: 100, output_tokens: 20, total_tokens: 120 },
        output: [{ type: 'message', content: [{ type: 'output_text', text: '{"events":[]}' }] }],
      });
    });
    expect(await executeFlightReview(ledger, env, transport, 'WATCHER')).toBe('fixture-run');
    expect(order).toEqual(['reserve', 'post']);
    expect(transport).toHaveBeenCalledTimes(1);
    expect(ledger.finish).toHaveBeenCalledWith(
      expect.objectContaining({
        receipt: expect.objectContaining({
          input: 100,
          output: 20,
          assessment: '{"events":[]}',
        }),
      }),
    );
  });
  it('denies without a Watcher credential or failed reservation, with zero provider calls', async () => {
    const ledger = {
      job: 'fixture-job',
      reserve: vi.fn(async (): Promise<string> => {
        throw Error('COST_ADMISSION_FAILED');
      }),
      checkpoint: vi.fn(async () => {}),
      finish: vi.fn(async () => null),
    };
    const transport = vi.fn<typeof fetch>();
    await executeFlightReview(
      ledger,
      { APP_ENV: 'qa', OPENAI_API_KEY: 'no-fallback' },
      transport,
      'WATCHER',
    );
    expect(ledger.reserve).not.toHaveBeenCalled();
    await executeFlightReview(ledger, env, transport, 'WATCHER');
    expect(transport).not.toHaveBeenCalled();
    expect(ledger.finish).toHaveBeenLastCalledWith(
      expect.objectContaining({ diagnostic: expect.objectContaining({ attempted: false }) }),
    );
  });
  it('records uncertainty after a provider send and never retries the POST', async () => {
    const ledger = {
      job: 'fixture-job',
      reserve: vi.fn(async () => wire),
      checkpoint: vi.fn(async () => {}),
      finish: vi.fn(async () => null),
    };
    const transport = vi
      .fn<typeof fetch>()
      .mockRejectedValue(new DOMException('timeout', 'TimeoutError'));
    await executeFlightReview(ledger, env, transport, 'WATCHER');
    expect(transport).toHaveBeenCalledTimes(1);
    expect(ledger.finish).toHaveBeenCalledWith(
      expect.objectContaining({
        receipt: null,
        diagnostic: expect.objectContaining({ attempted: true, code: 'TIMEOUT_AFTER_SEND' }),
      }),
    );
  });
});
