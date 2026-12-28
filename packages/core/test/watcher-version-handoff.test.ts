import { describe, it, expect } from 'vitest';
import { extractSourceDocument, classifySourceChange } from '../src/agents/source-semantics';
import { officialVersionArticleLinks } from '../src/agents/source-semantics';
describe('Watcher lead to official literal commercial variants', () => {
  it('follows only model-directed articles inside an approved official media root', () => {
    const root = 'https://www.gwmmotors.com.br/pt/media-center';
    const label = 'GWM Ora 5 nova versão BEV45';
    expect(
      officialVersionArticleLinks(
        `<a href="${root}/news/2026/ora-5">${label}</a>
      <a href="https://evil.test/news/ora-5">${label}</a>
      <a href="${root}/news/2026/other">Ora 03 BEV45</a>
      <a href="${root}/news/2026/query?redirect=evil">${label}</a>`,
        root,
        'Ora 5',
      ),
    ).toEqual([root + '/news/2026/ora-5']);
  });
  const input = {
    brand: 'GWM',
    url: 'https://www.gwmmotors.com.br/pt/modelos/ora5',
    sourceType: 'MODEL_PAGE',
    knownModels: ['Ora 5'],
  };
  it('keeps BEV45 and BEV58 distinct and never infers MY from launch dates', () => {
    const doc = extractSourceDocument({
      ...input,
      html: '<main>ORA 5 BEV45 chega em janeiro de 2027. ORA 5 BEV58.</main>',
    });
    expect(doc?.vehicles.map((v) => [v.version, v.modelYear])).toEqual([
      ['BEV45', null],
      ['BEV58', null],
    ]);
  });
  it('requires a known exact model and adjacent literal version', () => {
    expect(
      extractSourceDocument({
        ...input,
        html: '<main>Ora 03 BEV45. Ora 5 ganha nova bateria de 45,3 kWh em 2027.</main>',
      })?.vehicles,
    ).toEqual([]);
  });
  it('reconciles new extracted identities even when the stored text was identical', () => {
    const current = extractSourceDocument({ ...input, html: '<main>ORA 5 BEV45</main>' })!;
    expect(
      classifySourceChange({
        sourceType: 'MODEL_PAGE',
        changeType: 'CONTENT_CHANGED',
        current,
        previous: { ...current, vehicles: [], fingerprint: 'old' },
      }).state,
    ).toBe('RELEVANT');
    expect(
      classifySourceChange({
        sourceType: 'MODEL_PAGE',
        changeType: 'CONTENT_CHANGED',
        current,
        previous: current,
      }).state,
    ).toBe('IRRELEVANT');
  });
});
