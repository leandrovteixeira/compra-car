import { describe, it, expect } from 'vitest';
import {
  extractJeepVersionClaims,
  readJeepSpecSnapshot,
  classifySupervisedSpecClaims27,
} from '@compra-car/core/agents';
import { jeepSpecFixture } from './jeep-spec-fixture';
import { fetchJeepSpecSource } from '../jeep-spec-source';
import { PriceExecutionDiagnostics } from '@compra-car/adapter-openai';
describe('Jeep independent per-version technical source', () => {
  it('records source HTTP status without provider send or raw response text', async () => {
    const d = new PriceExecutionDiagnostics('fixture', 'attempt', 'SPEC_INTELLIGENCE');
    d.stage('SOURCE_RESEARCH');
    const transport = (async () =>
      new Response('untrusted-body-not-for-logs', { status: 503 })) as typeof fetch;
    try {
      await fetchJeepSpecSource(1240, transport);
      throw Error('TEST_EXPECTED_HTTP_FAILURE');
    } catch (error) {
      expect(d.failure(error)).toMatchObject({
        code: 'AGENT_HTTP_503',
        httpStatus: 503,
        sendState: 'NOT_STARTED',
        stage: 'SOURCE_RESEARCH',
      });
      expect(JSON.stringify(d.snapshot())).not.toContain('untrusted-body');
    }
  });
  it.each([1240, 1241] as const)('extracts only four explicit fields for %s', (id) => {
    const { snapshot } = jeepSpecFixture(id);
    const claims = extractJeepVersionClaims(snapshot);
    expect(claims).toHaveLength(4);
    expect(claims.every((c) => c.sourceExcerpt && c.locator.includes(snapshot.mvs))).toBe(true);
    expect(claims.find((c) => c.label === 'Potência máxima')?.rawValue).toBe(
      id === 1240 ? '272' : '176',
    );
    expect(claims.some((c) => /frenagem|altura|comprimento|ausente/iu.test(c.label))).toBe(false);
    const result = classifySupervisedSpecClaims27({
      brand: 'Jeep',
      model: 'Compass',
      version: snapshot.version,
      modelYear: 2027,
      documentSha256: snapshot.technicalSha256,
      claims,
      catalog: [],
      aliases: [],
    });
    expect(result.every((c) => c.requiresReview)).toBe(true);
  });
  it('rejects swapped PDF, different MY, duplicate trim and wrong canonical version', () => {
    const { row, html } = jeepSpecFixture();
    for (const rows of [
      [{ ...row, sheetDownloadFile: 'serie-s-mhev-my27.pdf' }],
      [{ ...row, year: '2026' }],
      [row, row],
      [{ ...row, versionName: 'COMPASS SPORT 2027' }],
    ])
      expect(() => readJeepSpecSnapshot(html(rows), 1240)).toThrow(
        'SPEC_SOURCE_IDENTITY_UNVERIFIED',
      );
    expect(() => readJeepSpecSnapshot(html([row]), 1241)).toThrow(
      'SPEC_SOURCE_IDENTITY_UNVERIFIED',
    );
  });
  it('does not invalidate technical work when only Price changes', () => {
    const { row, html, snapshot } = jeepSpecFixture();
    const changed = readJeepSpecSnapshot(html([{ ...row, price: '999999' }]), 1240);
    expect(changed.htmlSha256).not.toBe(snapshot.htmlSha256);
    expect(changed.technicalSha256).toBe(snapshot.technicalSha256);
  });
});
