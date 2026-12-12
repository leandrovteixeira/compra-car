import { describe, expect, it, vi } from 'vitest';
import { prepareBoundedRequest } from '../src/bounded-execution';

const scope = { jobId: 'job', agent: 'PRICE_INTELLIGENCE', target: 'mmv/my' };
const request = {
  model: 'gpt-5.6-luna',
  input: 'payload',
  instructions: 'system',
  text: { format: { type: 'json_schema', schema: { type: 'object' } } },
  max_output_tokens: 1100,
  service_tier: 'default',
  prompt_cache_retention: 'in_memory',
  store: false,
} as const;
const policy = {
  version: 1,
  model: request.model,
  inputTokens: 20_000,
  outputTokens: 1100,
  inputUsdPerMillion: 1,
  outputUsdPerMillion: 2.4,
  marginBasisPoints: 2000,
  maximumUsd: 0.03,
};

describe('bounded request', () => {
  it('counts and reserves the same conservative envelope without the optional legacy cache field', async () => {
    const compatible = { ...request, prompt_cache_retention: undefined };
    const prepared = await prepareBoundedRequest(scope, compatible, policy, async () => 100);
    const send = vi.fn(async (request: unknown) => {
      void request;
      return 'done';
    });
    await prepared.execute(async () => undefined, send);
    expect(prepared.authorization).toMatchObject({
      maximumUsd: 0.00276,
      inputTokens: 120,
      calls: 1,
      retries: 0,
    });
    expect(send.mock.calls[0]?.[0]).not.toHaveProperty('prompt_cache_retention');
  });
  it('counts instructions and schema and sends only the captured request after authorization', async () => {
    const count = vi.fn(async () => 10_000);
    const mutable = { ...request, input: 'original' };
    const prepared = await prepareBoundedRequest(scope, mutable, policy, count);
    mutable.input = 'modified';
    expect(count).toHaveBeenCalledWith({
      model: request.model,
      input: 'original',
      instructions: request.instructions,
      text: request.text,
    });
    const authorize = vi.fn(async () => undefined);
    const send = vi.fn(async () => 'done');
    await expect(prepared.execute(authorize, send)).resolves.toBe('done');
    expect(authorize).toHaveBeenCalledWith(
      expect.objectContaining({
        inputTokens: 12_000,
        maximumUsd: 0.01464,
        calls: 1,
        retries: 0,
        tools: 0,
      }),
    );
    expect(send).toHaveBeenCalledWith({ ...request, input: 'original' });
  });

  it('blocks tools, oversized input and excessive output before dispatch', async () => {
    const toolRequest = { ...request, tools: [{ type: 'web_search' }] };
    const count = vi.fn(async () => 20_000);
    await expect(prepareBoundedRequest(scope, toolRequest, policy, count)).rejects.toThrow(
      'OUTSIDE_ENVELOPE',
    );
    await expect(
      prepareBoundedRequest(scope, { ...request, max_output_tokens: 1101 }, policy, count),
    ).rejects.toThrow('OUTSIDE_ENVELOPE');
    expect(count).not.toHaveBeenCalled();
    await expect(prepareBoundedRequest(scope, request, policy, count)).rejects.toThrow(
      'OUTSIDE_ENVELOPE',
    );
  });

  it('rejects a different model and a failed official count before authorization', async () => {
    const count = vi.fn(async () => {
      throw new Error('counter unavailable');
    });
    await expect(
      prepareBoundedRequest(scope, { ...request, model: 'different' }, policy, count),
    ).rejects.toThrow('OUTSIDE_ENVELOPE');
    expect(count).not.toHaveBeenCalled();
    await expect(prepareBoundedRequest(scope, request, policy, count)).rejects.toThrow(
      'counter unavailable',
    );
  });

  it('keeps the counted schema stable and gives a different hash to a changed schema', async () => {
    const count = async () => 100;
    const schema = { type: 'object' };
    const mutable = { ...request, text: { format: { type: 'json_schema', schema } } };
    const original = await prepareBoundedRequest(scope, mutable, policy, count);
    schema.type = 'array';
    const modified = await prepareBoundedRequest(scope, mutable, policy, count);
    expect(original.authorization.requestHash).not.toBe(modified.authorization.requestHash);
    const send = vi.fn(async () => undefined);
    await original.execute(async () => undefined, send);
    expect(send).toHaveBeenCalledWith(request);
  });

  it('does not retry a send with uncertain billing or send after authorization fails', async () => {
    const count = async () => 100;
    const authorize = vi.fn(async () => undefined);
    const send = vi.fn(async () => {
      throw new Error('timeout');
    });
    const prepared = await prepareBoundedRequest(scope, request, policy, count);
    await expect(prepared.execute(authorize, send)).rejects.toThrow('timeout');
    await expect(prepared.execute(authorize, send)).rejects.toThrow('ALREADY_ATTEMPTED');
    expect(send).toHaveBeenCalledTimes(1);
    const denied = await prepareBoundedRequest(scope, request, policy, count);
    await expect(
      denied.execute(async () => {
        throw new Error('denied');
      }, send),
    ).rejects.toThrow('denied');
    expect(send).toHaveBeenCalledTimes(1);
  });
});
