import { describe, expect, it } from 'vitest';
import {
  validateExplicitSourceModelYear, assertSourceModelYearBeforeSpecApplication,
} from './source-model-year-evidence';

const jeepPdf =
  'https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/sport-flex-my27.pdf';
const peugeotPdf =
  'https://www.peugeot.com.br/content/dam/peugeot/ficha-tecnica/208-my26/fichas-tecnicas-208-my26.pdf';
const peugeotConfigurator = 'https://www.peugeot.com.br/gama/peugeot-208/monte.html';

describe('explicit manufacturer source MY verification', () => {
  it('accepts the Jeep Sport Flex MY27 PDF for a 2027 target', () => {
    expect(validateExplicitSourceModelYear({ sourceUrl: jeepPdf, targetModelYear: 2027 }).status)
      .toBe('MATCH');
  });
  it('rejects Peugeot MY26 PDF as MY2027 evidence', () => {
    expect(validateExplicitSourceModelYear({ sourceUrl: peugeotPdf, targetModelYear: 2027 }).status)
      .toBe('MISMATCH');
    expect(() => assertSourceModelYearBeforeSpecApplication({
      sourceUrl: peugeotPdf, targetModelYear: 2027,
    })).toThrow('SPEC_SOURCE_MY_MISMATCH');
  });
  it('does not turn the commercial label 26/27 into an authoritative MY', () => {
    expect(validateExplicitSourceModelYear({
      sourceUrl: peugeotConfigurator,
      sourceLabel: '208 GT T200 MHEV AT 26/27',
      targetModelYear: 2027,
    }).status).toBe('UNRESOLVED');
  });
  it('fails closed if source headings explicitly disagree', () => {
    expect(validateExplicitSourceModelYear({
      sourceUrl: jeepPdf, sourceLabel: 'MODEL YEAR 2026',
      targetModelYear: 2027,
    }).status).toBe('CONFLICT');
  });
});
