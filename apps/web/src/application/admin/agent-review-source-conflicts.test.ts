import { describe, expect, it } from 'vitest';
import {
  buildReviewProjection,
  type LegacyDiscovery,
  type LegacyRun,
} from './agent-review-projection';

describe('official source identity conflicts', () => {
  it('preserves real conflicts beside known versions while suppressing generic duplicates', () => {
    const r: LegacyRun = {
      id: 'r',
      agent_type: 'MMV_DISCOVERY',
      brand: 'Ford',
      market: 'BR',
      status: 'COMPLETED',
      started_at: '2026-12-13T22:10:56Z',
    };
    const known: LegacyDiscovery = {
      id: 'known',
      run_id: r.id,
      finding_type: 'NEW_MODEL',
      fingerprint: 'known',
      subject_key: null,
      title: 'Ford Transit Minibus',
      summary: null,
      confidence: null,
      subject: { brand: 'Ford', model: 'Transit Minibus' },
      proposal: {
        action: 'STAGE_MMV_IDENTITIES',
        identities: [
          { brand: 'Ford', model: 'Transit Minibus', officialVersionLabel: 'Minibus 14+1 MT' },
        ],
      },
      payload: {},
      created_at: '2026-12-12T00:00:00Z',
    };
    const generic: LegacyDiscovery = {
      ...known,
      id: 'generic',
      finding_type: 'AMBIGUOUS_MMV',
      proposal: null,
      payload: { reasonCode: 'AMBIGUOUS_IDENTITY' },
    };
    const conflict: LegacyDiscovery = {
      ...generic,
      id: 'source-minibus',
      subject: {
        ...generic.subject,
        sourceUrl: 'https://www.ford.com.br/ford-pro/transit-minibus/',
      },
      payload: { reasonCode: 'AMBIGUOUS_IDENTITY', sourceDiagnosticCode: 'VARIANT_LABEL_CONFLICT' },
    };
    const modelConflict: LegacyDiscovery = {
      ...conflict,
      id: 'source-model',
      payload: {
        reasonCode: 'AMBIGUOUS_IDENTITY',
        sourceDiagnosticCode: 'VISIBLE_AND_STRUCTURED_MODEL_CONFLICT',
      },
    };
    const p = buildReviewProjection(
      [known, generic, conflict, modelConflict],
      new Map([[r.id, r]]),
      new Map(),
    );
    expect(p.cases.map((c) => c.finding.id).sort()).toEqual([
      'known',
      'source-minibus',
      'source-model',
    ]);
    expect(p.diagnostics.redundantAmbiguities).toBe(1);
    expect(
      p.cases
        .filter((c) => c.finding.id.startsWith('source-'))
        .every(
          (c) =>
            c.kind === 'MMV_AMBIGUOUS' &&
            c.selectedIdentity === null &&
            c.recommendation.includes('conflitantes'),
        ),
    ).toBe(true);
  });
});
