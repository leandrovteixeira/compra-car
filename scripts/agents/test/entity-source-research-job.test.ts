import { describe, it, expect, vi, beforeEach } from 'vitest';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
const mocked = vi.hoisted(() => ({ context: vi.fn(), checkpoint: vi.fn(), monitor: vi.fn() }));
vi.mock('@compra-car/adapter-supabase/entity-source-research', () => ({
  readEntitySourceResearch: mocked.context,
  checkpointEntitySourceResearch: mocked.checkpoint,
}));
vi.mock('../source-monitor', () => ({ monitorBrandSources: mocked.monitor }));
import { investigateEntitySources } from '../entity-source-research-job';
const db = {} as LegacySupabaseClient;
describe('existing Worker entity source research', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocked.context.mockResolvedValue({
      brand: 'GWM',
      model: 'Ora 5',
      request: {
        version: 'ENTITY_SOURCE_RESEARCH_V1',
        kind: 'MM',
        id: 'canonical-id',
        goal: 'PRICE_RESEARCH',
      },
    });
    mocked.checkpoint.mockResolvedValue(undefined);
  });
  it('records bounded research and never equates observation with coverage', async () => {
    mocked.monitor.mockImplementation(async (_db, _brand, _market, options) => {
      await options.onObservation({ snapshotId: 'snapshot', evidenceState: 'FIRST_OBSERVATION' });
      return { checked: 1, unavailable: 0 };
    });
    expect(await investigateEntitySources(db, 'job', 'claim')).toMatchObject({
      providerCalls: 0,
      costUsd: 0,
    });
    expect(mocked.monitor.mock.calls[0][3]).toMatchObject({ maximumEntries: 3 });
    const receipt = mocked.checkpoint.mock.calls.at(-1)![3];
    expect(receipt).toMatchObject({
      satisfiesCoverage: false,
      applicationAuthorized: false,
      outcome: 'SOURCE_OBSERVED_APPLICABILITY_NOT_ESTABLISHED',
    });
    expect(receipt.request).not.toHaveProperty('productId');
  });
  it('retains source failures as an explicit recoverable outcome', async () => {
    mocked.monitor.mockRejectedValue(Error('SOURCE_UNAVAILABLE'));
    await expect(investigateEntitySources(db, 'job', 'claim')).rejects.toThrow(
      'SOURCE_UNAVAILABLE',
    );
    expect(mocked.checkpoint.mock.calls.at(-1)![3]).toMatchObject({
      outcome: 'SOURCE_INVESTIGATION_FAILED',
      providerCalls: 0,
    });
  });
  it('keeps an absent connector as a domain blocker without hiding infrastructure failures', async () => {
    mocked.monitor.mockRejectedValue(Error('BRAND_CONNECTOR_REQUIRED'));
    expect(await investigateEntitySources(db, 'job', 'claim')).toMatchObject({
      outcome: 'SOURCE_UNAVAILABLE',
      checked: 0,
    });
    expect(mocked.checkpoint.mock.calls.at(-1)![3]).toMatchObject({
      outcome: 'SOURCE_UNAVAILABLE',
      satisfiesCoverage: false,
    });
  });
});
