import { describe, expect, it } from 'vitest';
import {
  isActionableReview,
  reviewInvestigationMessage,
  reconciledReviewPresentation,
  type ReviewActionability,
} from '../src/agent-platform/actionable-review';

const contract = (
  status: ReviewActionability['status'],
  actions: string[],
): ReviewActionability => ({
  revision: 'ACTIONABLE_REVIEW_V1',
  status,
  actions,
  reason: 'fixture',
  agent: 'PRICE_INTELLIGENCE',
  brand: 'GWM',
  recovery: null,
});
describe('universal actionable review contract', () => {
  it.each([
    'MMV_DISCOVERY',
    'FIPE_MAPPING',
    'PRODUCT_YEAR',
    'SPEC_INTELLIGENCE',
    'PRICE_INTELLIGENCE',
  ])('projects only the reconciled contract for %s', (agent) => {
    const ready = {
      ...contract('READY', ['ACCEPT', 'REJECT']),
      agent,
      reason: 'CURRENT_VERIFIED_PROOF',
    };
    expect(reconciledReviewPresentation(ready)).toMatchObject({
      reasonCode: 'CURRENT_VERIFIED_PROOF',
      actionable: true,
      evidenceAssessment: { readiness: 'READY', reason: 'CURRENT_VERIFIED_PROOF' },
    });
    const changed = {
      ...ready,
      status: 'INVESTIGATING' as const,
      actions: [],
      reason: 'SOURCE_CHANGED',
    };
    expect(reconciledReviewPresentation(changed)).toMatchObject({
      reasonCode: 'SOURCE_CHANGED',
      actionable: false,
    });
    expect(reconciledReviewPresentation({ ...ready, status: 'DECIDED' })).toMatchObject({
      actionable: false,
      recommendation: 'Decisão registrada.',
    });
    expect(ready.reason).toBe('CURRENT_VERIFIED_PROOF');
  });
  it('does not fall back to original finding diagnostics when current state is unavailable', () => {
    expect(reconciledReviewPresentation(undefined)).toMatchObject({
      reasonCode: null,
      evidenceAssessment: null,
      actionable: false,
    });
    expect(
      reconciledReviewPresentation(contract('HUMAN', ['CONFIRM_MY', 'REJECT'])).recommendation,
    ).toBe('Confirmar ano-modelo aplicável');
  });
  it.each(['GWM', 'KIA', 'BAIC', 'JEEP', 'VOLKSWAGEN'])(
    'requires an effective decision for %s',
    (brand) => {
      expect(isActionableReview({ ...contract('READY', ['ACCEPT', 'REJECT']), brand })).toBe(true);
      expect(isActionableReview({ ...contract('HUMAN', ['CONFIRM_MY', 'REJECT']), brand })).toBe(
        true,
      );
      expect(isActionableReview({ ...contract('INVESTIGATING', ['REJECT']), brand })).toBe(false);
      expect(isActionableReview({ ...contract('DECIDED', ['ACCEPT']), brand })).toBe(false);
    },
  );
  it('does not promote rejection-only, postponement-only or unknown contracts', () => {
    expect(isActionableReview(contract('HUMAN', ['REJECT']))).toBe(false);
    expect(isActionableReview(contract('READY', ['POSTPONE']))).toBe(false);
    expect(isActionableReview(undefined)).toBe(false);
    expect(
      isActionableReview({
        ...contract('READY', ['ACCEPT']),
        revision: 'unknown' as 'ACTIONABLE_REVIEW_V1',
      }),
    ).toBe(false);
  });
  it.each(['RESOLVE_MMV', 'CANONICALIZE_SPEC', 'ACCEPT', 'CONFIRM_MY'])(
    'supports the implemented %s flow',
    (action) => {
      expect(isActionableReview(contract('HUMAN', [action, 'REJECT']))).toBe(true);
    },
  );
  it('uses business wording for investigation gaps', () => {
    expect(reviewInvestigationMessage('NO_VERIFIED_PRICE_SEGMENT')).toContain(
      'condições comerciais',
    );
    expect(reviewInvestigationMessage('LITERAL_MODEL_YEAR_OR_IDENTITY_REQUIRED')).toContain(
      'ano-modelo',
    );
    expect(reviewInvestigationMessage('BLOCKED_BUDGET')).toContain('orçamento');
  });
});
