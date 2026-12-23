import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import {
  classifySourceChange,
  extractSourceDocument,
  type SourceDocument,
} from '../src/agents/source-semantics';

const capture = JSON.parse(
  readFileSync(new URL('./fixtures/s28g-kia-niro.json', import.meta.url), 'utf8'),
).html as string;
const parse = (
  html: string,
  sourceType = 'MODEL_PAGE',
  brand = 'Kia',
  url = 'https://www.kia.com.br/niro',
) => extractSourceDocument({ html, sourceType, brand, url });
const classify = (
  previous: SourceDocument | null,
  current: SourceDocument | null,
  sourceType = 'MODEL_PAGE',
  changeType = 'CONTENT_CHANGED',
) => classifySourceChange({ previous, current, sourceType, changeType });
describe('BAIC official identity', () => {
  it('preserves nested articles and separates labeled cells from campaign dates', () => {
    const html = `<main>Arcfox T1 T1 PRO R$ 129.900 T1 MAX R$ 139.900
    <article data-versao-painel="pro">Arcfox T1 PRO R$ <strong data-preco="129900">129.900</strong>* *Válido até 31/12/2026.</article>
    <button data-col="pro">T1 PRO</button><button data-col="max">T1 MAX</button>
    <div role="row"><span role="rowheader">AEB</span>
    <span role="cell" data-col="max" data-rotulo="MAX"><span>Sim</span></span>
    <span role="cell" data-col="pro" data-rotulo="PRO">Não disponível</span></div></main>`;
    const doc = parse(html, 'MODEL_PAGE', 'BAIC', url)!;
    expect(doc.vehicles.map((v) => v.rows)).toEqual([
      [['AEB', 'Não disponível']],
      [['AEB', 'Sim']],
    ]);
    expect(doc.vehicles[0]?.offer?.amount).toBe(129900);
    expect(doc.vehicles[1]?.offer).toBeUndefined();
    expect(doc.vehicles.every((v) => v.modelYear === null)).toBe(true);
    expect(
      parse(html.replace('129900', '139900'), 'MODEL_PAGE', 'BAIC', url)?.vehicles[0]?.offer,
    ).toBeUndefined();
  });
  const url = 'https://www.baicauto.com.br/veiculos/arcfox-t1';
  it('hands off literal versions on first observation without inventing MY', () => {
    const html = 'ARCFOX T1 T1 PRO R$ 129.900 T1 MAX R$ 139.900 T5 MAX R$219.990';
    const doc = parse(html, 'MODEL_PAGE', 'BAIC', url)!;
    expect(doc.vehicles.map((v) => [v.model, v.version, v.modelYear])).toEqual([
      ['Arcfox T1', 'PRO', null],
      ['Arcfox T1', 'MAX', null],
    ]);
    expect(classify(null, doc, 'MODEL_PAGE', 'FIRST_OBSERVATION').state).toBe('RELEVANT');
    expect(
      parse(html, 'MODEL_PAGE', 'BAIC', url.replace('www.baicauto.com.br', 'example.org'))
        ?.vehicles,
    ).toEqual([]);
    expect(
      parse('BAIC Arcfox T5 Max* R$219.990', 'MODEL_PAGE', 'BAIC', url.replace('t1', 't5'))
        ?.vehicles[0]?.version,
    ).toBe('MAX');
    expect(parse('BAIC Arcfox T1 em breve', 'MODEL_PAGE', 'BAIC', url)?.vehicles).toEqual([]);
  });
});
describe('28G semantic evidence, independent from transport hashes', () => {
  it('extracts real captured Kia tab-bound literal versions and distinct PY/MY', () => {
    const doc = parse(capture)!;
    expect(doc.vehicles).toMatchObject([
      { model: 'Niro', version: 'EX', productionYear: 2026, modelYear: 2027 },
      { model: 'Niro', version: 'SX PRESTIGE', productionYear: 2026, modelYear: 2027 },
    ]);
    expect(doc.vehicles).toHaveLength(2);
    expect(classify(null, doc, 'MODEL_PAGE', 'FIRST_OBSERVATION')).toMatchObject({
      state: 'RELEVANT',
    });
  });
  it('does not infer a variant from a marketing heading, URL or model-year filename', () => {
    expect(parse('<h1>Kia Niro EX 2027</h1>')!.vehicles).toEqual([]);
  });
  it('does not associate a tab with a different panel or infer an unprinted MY', () => {
    expect(parse(capture.replace(/role="tabpanel"/gu, 'role="different"'))!.vehicles).toEqual([]);
    expect(
      parse(capture.replace(/Ano 2026, Modelo 2027/gu, 'Ano atual'))!.vehicles.every(
        (v) => v.modelYear === null,
      ),
    ).toBe(true);
  });
  it('recognizes a new relevant official MY without modifying a historical capture', () => {
    expect(
      classify(parse(capture), parse(capture.replace(/Modelo 2027/gu, 'Modelo 2028'))),
    ).toEqual({ state: 'RELEVANT', reason: 'OFFICIAL_AUTOMOTIVE_CONTENT_CHANGED' });
  });
  it('ignores scripts, cookies in navigation and identical semantic text', () => {
    const first = parse(capture)!;
    const next = parse('<nav>Cookies 123</nav>' + capture + '<script>nonce=456</script>')!;
    expect(first.fingerprint).toBe(next.fingerprint);
    expect(classify(first, next)).toMatchObject({ state: 'IRRELEVANT' });
  });
  it('discards a demonstrably editorial delta and preserves uncertainty when facts are mixed', () => {
    expect(
      classify(
        parse('<article>Campanha ganha filme.</article>'),
        parse('<article>Campanha ganha patrocínio.</article>'),
        'MEDIA_CENTER',
      ),
    ).toMatchObject({ state: 'IRRELEVANT', reason: 'EDITORIAL_ONLY_NO_AUTOMOTIVE_CHANGE' });
    expect(
      classify(
        parse('<article>Campanha ganha filme.</article>'),
        parse('<article>Campanha do novo modelo custa R$ 100.</article>'),
        'MEDIA_CENTER',
      ),
    ).toMatchObject({ state: 'UNKNOWN' });
  });
  it('does not invent differences or consume hashes without original content (Jeep regression)', () => {
    expect(classify(null, null, 'MEDIA_CENTER')).toEqual({
      state: 'UNKNOWN',
      reason: 'HISTORICAL_CONTENT_UNAVAILABLE',
    });
    expect(
      classify(null, parse('<article>Campanha atual</article>'), 'MEDIA_CENTER'),
    ).toMatchObject({ state: 'UNKNOWN' });
    expect(classify(null, null, 'MEDIA_CENTER', 'FIRST_OBSERVATION')).toMatchObject({
      state: 'BASELINE',
    });
  });
  it('isolates the Kia structure by official brand/host', () => {
    expect(parse(capture, 'MODEL_PAGE', 'Jeep')!.vehicles).toEqual([]);
    expect(parse(capture, 'MODEL_PAGE', 'Kia', 'https://example.org/niro')!.vehicles).toEqual([]);
  });
  it('fails closed on unsupported sizes', () => {
    expect(parse('x'.repeat(3_000_001))).toBeNull();
  });
  it('accepts visible explicit schema.org Vehicle identity but not Product names alone', () => {
    const vehicle = {
      '@type': 'Vehicle',
      brand: 'Kia',
      model: 'Niro',
      vehicleConfiguration: 'EX',
      vehicleModelDate: '2027',
    };
    const html =
      '<main>Niro EX</main><script type="application/ld+json">' +
      JSON.stringify(vehicle) +
      '</script>';
    expect(parse(html)!.vehicles).toMatchObject([
      { model: 'Niro', version: 'EX', modelYear: 2027 },
    ]);
    expect(parse(html.replace('Vehicle', 'Product'))!.vehicles).toEqual([]);
    expect(parse(html.replace('"brand":"Kia"', '"brand":"Jeep"'))!.vehicles).toEqual([]);
  });
});
