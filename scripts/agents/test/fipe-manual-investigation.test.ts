import { beforeEach, describe, expect, it, vi } from 'vitest';
const mocks = vi.hoisted(() => ({
  read: vi.fn(),
  fallback: vi.fn(),
  upsert: vi.fn(),
  target: vi.fn(),
  years: vi.fn(),
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  recordFipeValuations: vi.fn(async () => {}),
  createLegacySupabaseClient: () => ({}),
  fipeInvestigationRepository: () => ({
    target: mocks.target,
    modelYears: mocks.years,
    stageCandidate: mocks.upsert,
  }),
}));
vi.mock('../fipe-agent-pilot', () => ({ readFipeJson: mocks.read, runFipePilot: mocks.fallback }));
import { runFipeManualInvestigation } from '../fipe-manual-investigation';
const env = {
  APP_ENV: 'qa',
  SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
  SUPABASE_SERVER_KEY: 'fixture',
};
const scope = { brand: 'GWM', mmvId: 'fixture', code: '096018-7', originalCode: '096018-7' };
const observation = {
  codeFipe: '096018-7',
  brand: 'GWM',
  model: 'Ora 05',
  modelYear: 2027,
  fuel: 'Elétrico',
  referenceMonth: 'dezembro de 2026',
};
beforeEach(() => {
  vi.clearAllMocks();
  mocks.upsert.mockResolvedValue({ error: null });
  mocks.target.mockResolvedValue({
    id: 'fixture',
    brand: 'GWM',
    model: 'Ora 5',
    official_version_label: 'BEV58',
  });
  mocks.years.mockResolvedValue([2027]);
  mocks.fallback.mockResolvedValue({ requests: 2, candidateCount: 0, valuationCount: 0 });
  mocks.read.mockResolvedValueOnce([{ code: '2027-3' }]).mockResolvedValueOnce(observation);
});
describe('operator FIPE investigation never directly applies a mapping', () => {
  it('keeps exact code and generic BEV58 correspondence in review', async () => {
    const result = await runFipeManualInvestigation(env, scope, () => {});
    expect(result.outcome).toBe('REVIEW_REQUIRED');
    expect(result.officialValidated).toBe(false);
    expect(mocks.upsert.mock.calls[0]![0].evidence.originalCode).toBe(scope.code);
  });
  it('preserves missing-leading-zero input and proposes the normalized code', async () => {
    expect(
      (await runFipeManualInvestigation(env, { ...scope, originalCode: '96018-7' }, () => {}))
        .outcome,
    ).toBe('CORRECTION_SUGGESTED');
  });
  it.each([{ brand: 'Jeep' }, { model: 'Ora 03' }, { fuel: 'Híbrido' }])(
    'rejects incompatible source %j',
    async (patch) => {
      mocks.read
        .mockReset()
        .mockResolvedValueOnce([{ code: '2027-3' }])
        .mockResolvedValueOnce({ ...observation, ...patch });
      const result = await runFipeManualInvestigation(env, scope, () => {});
      expect(result.candidateCount).toBe(0);
      expect(mocks.upsert).not.toHaveBeenCalled();
    },
  );
  it('uses model-directed recovery for a mistyped check digit', async () => {
    mocks.read.mockReset().mockRejectedValueOnce(new Error('FIPE_HTTP_404'));
    mocks.fallback.mockResolvedValue({ requests: 4, candidateCount: 1, valuationCount: 1 });
    expect(
      (
        await runFipeManualInvestigation(
          env,
          { ...scope, code: '096018-8', originalCode: '096018-8' },
          () => {},
        )
      ).outcome,
    ).toBe('CORRECTION_SUGGESTED');
  });
  it('does not claim official nonexistence from a secondary 404', async () => {
    mocks.read.mockReset().mockRejectedValueOnce(new Error('FIPE_HTTP_404'));
    mocks.fallback.mockResolvedValue({ requests: 2, candidateCount: 0, valuationCount: 0 });
    const result = await runFipeManualInvestigation(env, scope, () => {});
    expect(result.outcome).toBe('NOT_FOUND');
    expect(result.officialValidated).toBe(false);
    expect(result.reason).toBe('SECONDARY_DISCOVERY_NOT_FOUND_OFFICIAL_UNVERIFIED');
  });
  it('distinguishes unavailable source from a nonexistent code', async () => {
    mocks.read.mockReset().mockRejectedValueOnce(new Error('FIPE_HTTP_503'));
    expect((await runFipeManualInvestigation(env, scope, () => {})).outcome).toBe(
      'TEMPORARILY_UNAVAILABLE',
    );
  });
  it('fails closed for a substituted code in the response', async () => {
    mocks.read
      .mockReset()
      .mockResolvedValueOnce([{ code: '2027-3' }])
      .mockResolvedValueOnce({ ...observation, codeFipe: '096018-8' });
    await expect(runFipeManualInvestigation(env, scope, () => {})).rejects.toThrow(
      'FIPE_RESPONSE_UNEXPECTED',
    );
  });
});
