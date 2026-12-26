import { describe, expect, it } from 'vitest';
import {
  canDecideOperationalReview,
  reviewRowActions,
  validateReviewDecision,
  type ReviewQueueItem,
  type ReviewOperationalState,
} from '../src/agent-platform';

const item: ReviewQueueItem = {
  caseId: 'case',
  caseKind: 'PRICE_CHANGE',
  sourceAgent: 'PRICE',
  sourceFindingType: 'PRICE_CHANGE',
  businessKey: 'product:MY2027',
  title: 'Official price',
  shortDescription: 'Official source changed',
  recommendation: 'Review source',
  confidence: 1,
  evidenceCount: 1,
  primaryEvidenceUrl: 'https://example.com',
  evidencePreview: 'Price',
  observedAt: '2026-12-26T01:00:00Z',
  status: 'WAITING',
  snapshotFingerprint: 'source-v2',
  caseVersion: 1,
};
const command = {
  caseId: 'case',
  action: 'APPROVE' as const,
  expectedCaseVersion: 1,
  expectedSnapshotFingerprint: 'source-v2',
  idempotencyKey: 'human-click',
  actorId: 'operator',
};
describe('operational review lifecycle', () => {
  it.each<ReviewOperationalState>(['ARCHIVED', 'EXCLUDED', 'SUPPRESSED', 'RESOLVED'])(
    'prevents decisions for %s without rewriting human status',
    (state) => {
      const archived = { ...item, operationalState: state };
      expect(canDecideOperationalReview(state)).toBe(false);
      expect(reviewRowActions(archived)).toEqual([]);
      expect(() => validateReviewDecision(archived, command)).toThrow('ARCHIVED_REVIEW_CASE');
      expect(archived.status).toBe('WAITING');
    },
  );
  it('permits normal review of a new active evaluation', () => {
    expect(validateReviewDecision({ ...item, operationalState: 'ACTIVE' }, command)).toEqual({
      action: 'APPROVE',
      effect: 'WRITE_PRICE_HISTORY',
      target: null,
    });
  });
  it('does not reopen an approved or rejected item', () => {
    expect(reviewRowActions({ ...item, status: 'APPROVED', operationalState: 'ACTIVE' })).toEqual(
      [],
    );
    expect(reviewRowActions({ ...item, status: 'REJECTED', operationalState: 'ARCHIVED' })).toEqual(
      [],
    );
  });
});
