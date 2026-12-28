import { describe, expect, it, vi } from 'vitest';
import { monitorFipeYears } from '../fipe-agent-pilot';

const target = {
  code: '017106-9',
  brand: 'Jeep',
  path: '/cars/brands/29/models/11915/years',
  label: 'COMPASS Blackhawk Hurricane 2.0 4x4 TB Aut.',
  latest: 2027,
};
const valuation = {
  codeFipe: target.code,
  brand: target.brand,
  model: target.label,
  price: 'R$ 200.000,00',
  referenceMonth: 'janeiro de 2027',
  modelYear: 2028,
};
const years = ['2026-5', '2027-5', '32000-5', '2028-5', '2028-5'].map((code) => ({
  code,
  name: code,
}));

describe('confirmed FIPE code', () => {
  it('monitors a documented direct-code path without assuming commercial exclusivity', async () => {
    const direct = { ...target, path: '/cars/' + target.code + '/years' };
    const read = vi.fn().mockResolvedValueOnce(years).mockResolvedValueOnce(valuation);
    expect(await monitorFipeYears(direct, read, { count: 0, max: 3 })).toMatchObject([
      { model_year: 2028 },
    ]);
    expect(read.mock.calls).toEqual([[direct.path], [direct.path + '/2028-5']]);
  });
  it('requests only a newer MY and preserves the provider fuel code', async () => {
    const read = vi.fn().mockResolvedValueOnce(years).mockResolvedValueOnce(valuation);
    const result = await monitorFipeYears(target, read, { count: 0, max: 3 });
    expect(result).toMatchObject([
      { model_year: 2028, source_url: expect.stringMatching(/2028-5$/) },
    ]);
    expect(read.mock.calls).toEqual([[target.path], [target.path + '/2028-5']]);
  });
  it('stops after the year list once the product exists', async () => {
    const read = vi.fn().mockResolvedValue(years);
    expect(await monitorFipeYears({ ...target, latest: 2028 }, read, { count: 0, max: 3 })).toEqual(
      [],
    );
    expect(read).toHaveBeenCalledTimes(1);
  });
  it.each([
    { codeFipe: '017105-0' },
    { brand: 'Kia' },
    { model: 'Compass' },
    { modelYear: 2027 },
    { referenceMonth: 'janeiro de 2026' },
  ])('rejects conflicting evidence %o', async (patch) => {
    const read = vi
      .fn()
      .mockResolvedValueOnce(years)
      .mockResolvedValueOnce({ ...valuation, ...patch });
    expect(await monitorFipeYears(target, read, { count: 0, max: 3 })).toEqual([]);
  });
});
