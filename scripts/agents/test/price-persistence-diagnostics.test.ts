import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { PriceAgent } from '@compra-car/core/agents';
import { currentPriceDiagnostics, PriceExecutionDiagnostics } from '@compra-car/adapter-openai';
import { runPriceCli } from '../run-price';

const directories: string[] = [];
afterEach(async () => {
  for (const directory of directories.splice(0))
    await rm(directory, { recursive: true, force: true });
});
describe('Price response versus result persistence', () => {
  it('retains persisted-result evidence if completing the job fails afterwards', () => {
    const d = new PriceExecutionDiagnostics('job', 'attempt');
    d.sending();
    d.response({ id: 'resp_fixture', _request_id: 'req_fixture' });
    d.result('12345678-1234-4234-8234-123456789012', 'PERSISTED');
    d.stage('COMPLETE_JOB');
    expect(d.failure(Error('AGENT_JOB_COMPLETE_FAILED'))).toMatchObject({
      stage: 'COMPLETE_JOB',
      code: 'AGENT_JOB_COMPLETE_FAILED',
      resultState: 'PERSISTED',
      sendState: 'RESPONSE_RECEIVED',
      providerResponseId: 'resp_fixture',
    });
  });
  it.each([false, true])(
    'records result persistence outcome (persist succeeds: %s)',
    async (success) => {
      const root = await mkdtemp(join(tmpdir(), 'price-diagnostic-fixture-'));
      directories.push(root);
      const runId = '12345678-1234-4234-8234-123456789012';
      const agent = {
        run: vi.fn(async () => {
          const d = currentPriceDiagnostics()!;
          d.sending();
          d.response({ id: 'resp_fixture', _request_id: 'req_fixture' });
          return {
            targets: [],
            research: { snapshots: [], observations: [], usage: [] },
            bundle: { run: { id: runId, summary: {} }, findings: [] },
          };
        }),
      } as unknown as PriceAgent;
      const persistRunBundle = vi.fn(async (bundle: unknown) => {
        void bundle;
        if (!success) throw Error('secret-database-error');
      });
      const preserveBundle = vi.fn(async () => undefined);
      const logs: string[] = [];
      const code = await runPriceCli(
        ['--brand', 'KIA', '--persist-findings'],
        {},
        (line) => logs.push(line),
        root,
        { agent, persistence: { persistRunBundle }, preserveBundle },
      );
      expect(code).toBe(success ? 0 : 1);
      expect(persistRunBundle).toHaveBeenCalledTimes(1);
      expect(preserveBundle).toHaveBeenCalledWith(persistRunBundle.mock.calls[0]?.[0]);
      expect(preserveBundle.mock.invocationCallOrder[0]).toBeLessThan(
        persistRunBundle.mock.invocationCallOrder[0]!,
      );
      const diagnostic = JSON.parse(
        logs.find((line) => line.startsWith('PRICE_DIAGNOSTIC '))!.slice(17),
      );
      expect(diagnostic).toMatchObject({
        stage: 'PERSIST_RESULT',
        code: success ? null : 'PRICE_PERSISTENCE_FAILED',
        runId,
        sendState: 'RESPONSE_RECEIVED',
        providerResponseId: 'resp_fixture',
        resultState: success ? 'PERSISTED' : 'UNCERTAIN',
      });
      expect(logs.join('\n')).not.toContain('secret-database-error');
      expect(agent.run).toHaveBeenCalledTimes(1);
    },
  );
});
