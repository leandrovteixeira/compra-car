import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import type { ReviewArchiveHistoryItem } from '@compra-car/core/agent-platform';
import { ReviewArchiveHistory } from '../src/components/admin/review-archive-history';

const item: ReviewArchiveHistoryItem = {
  entityId: 'original',
  entityKind: 'FINDING',
  batchId: 'baseline',
  batchStatus: 'APPLIED',
  archivedAt: '2026-12-26T01:00:00Z',
  reason: 'QA_PILOT_BASELINE_RESET',
  classification: 'APPROVED',
  originalDecision: 'ACCEPT',
  title: 'Legacy PY2026 MY2027',
  agent: 'PRODUCT_YEAR',
  brand: 'BAIC',
  model: 'T1',
  version: 'PRO',
  modelYear: 2027,
  fingerprint: 'evidence-unchanged',
  findingId: 'original',
  runId: 'run-original',
  jobId: 'job-original',
  sourceUrl: null,
  reviews: [{ decision: 'ACCEPT', note: 'Original operator decision', at: '2026-12-25T12:00:00Z' }],
  caseDecisions: [],
};
describe('read-only archived review history', () => {
  it('exposes original proof and decision without any decision form or obsolete production year', () => {
    const html = renderToStaticMarkup(
      <ReviewArchiveHistory items={[item]} total={1766} page={1} />,
    );
    expect(html).toContain('/admin/agents/findings/original');
    expect(html).toContain('Original operator decision');
    expect(html).toContain('ACCEPT');
    expect(html).toContain('evidence-unchanged');
    expect(html).toContain('run-original');
    expect(html).toContain('baseline');
    expect(html).toContain('BAIC T1 PRO MY2027');
    expect(html).not.toContain('PY2026');
    expect(html).not.toContain('<form');
    expect(html).not.toContain('<button');
    expect(html).toContain('page=2');
  });
  it('renders empty history independently of active queue counts', () => {
    const html = renderToStaticMarkup(<ReviewArchiveHistory items={[]} total={0} page={1} />);
    expect(html).toContain('Nenhum item arquivado');
    expect(html).not.toContain('aguardando');
  });
});
