import { describe, expect, it } from 'vitest';
import {
  fipeSearchModelMatches,
  fipeGenericElectricCandidate,
} from '../src/agents/fipe-discovery-match';

const observed = {
  model: 'Ora 5',
  version: 'BEV58',
  powertrain: null,
  label: 'Ora 05',
  fuel: 'Elétrico',
  modelYear: 2027,
  validatedModelYears: [2027],
};
describe('FIPE discovery keeps generic evidence reviewable', () => {
  it('matches numeric spelling aliases in both directions without matching another model', () => {
    expect(fipeSearchModelMatches('Ora 5', 'Ora 05')).toBe(true);
    expect(fipeSearchModelMatches('Ora 05', 'Ora 5')).toBe(true);
    expect(fipeSearchModelMatches('Ora 5', 'Ora 03')).toBe(false);
    expect(fipeSearchModelMatches('Ora 5', 'Ora 50')).toBe(false);
  });
  it('admits generic electric evidence without asserting commercial exclusivity', () => {
    expect(fipeGenericElectricCandidate(observed)).toBe(true);
    expect(fipeGenericElectricCandidate({ ...observed, version: 'BEV45' })).toBe(true);
  });
  it.each([
    { label: 'Ora 03' },
    { label: 'Ora 05 GT' },
    { label: 'Ora 05 BEV45' },
    { fuel: 'Híbrido' },
    { fuel: 'Gasolina' },
    { validatedModelYears: [] },
    { modelYear: 2026 },
    { modelYear: 32000 },
    { version: 'PHEV' },
  ])('rejects conflicting or unproved evidence %j', (patch) => {
    expect(fipeGenericElectricCandidate({ ...observed, ...patch })).toBe(false);
  });
});
