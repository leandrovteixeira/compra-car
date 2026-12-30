import { describe, expect, it } from 'vitest';
import { classifyRuntimeFailure, runtimeRetry } from '../src/agents/runtime-job-policy';
describe('shared runtime failure and retry contract', () => {
  it.each([
    ['SOURCE_HTTP_503', 'SOURCE_UNAVAILABLE'],
    ['FIPE_RATE_LIMITED', 'SOURCE_UNAVAILABLE'],
    ['COMMERCIAL_BODY_LIMIT', 'EXTRACTION_INCOMPLETE'],
    ['SPEC_SOURCE_NOT_APPLICABLE', 'INSUFFICIENT_EVIDENCE'],
    ['FIPE_IDENTITY_AMBIGUOUS', 'AMBIGUOUS_IDENTITY'],
    ['COST_BUDGET_EXHAUSTED', 'BLOCKED_BUDGET'],
    ['AGENT_JOB_CLAIM_FAILED sqlstate=57014', 'TIMEOUT'],
    ['COMMERCIAL_CAPTURE_FAILED sqlstate=23514', 'INFRASTRUCTURE_FAILURE'],
  ])('classifies %s without conflating financial/source failures', (code, expected) => {
    expect(classifyRuntimeFailure(Error(code)).failureClass).toBe(expected);
  });
  it('does not expose arbitrary messages or credentials', () => {
    const r = classifyRuntimeFailure(Error('https://user:secret@private.internal?token=value'));
    expect(JSON.stringify(r)).not.toMatch(/secret|private|token|value/);
  });
  it('never retries an unchanged paid send or UNKNOWN exposure', () => {
    const f = classifyRuntimeFailure(Error('SOURCE_TIMEOUT'));
    expect(
      runtimeRetry(f, {
        attempts: 1,
        evidenceChanged: false,
        paidSendRecorded: true,
        unknownReservation: false,
      }),
    ).toBe('WAIT_CHANGED_EVIDENCE');
    expect(
      runtimeRetry(f, {
        attempts: 0,
        evidenceChanged: true,
        paidSendRecorded: false,
        unknownReservation: true,
      }),
    ).toBe('RECONCILIATION_REQUIRED');
    expect(
      runtimeRetry(f, {
        attempts: 3,
        evidenceChanged: false,
        paidSendRecorded: false,
        unknownReservation: false,
      }),
    ).toBe('WAIT_CHANGED_EVIDENCE_OR_SCHEDULE');
    expect(
      runtimeRetry(f, {
        attempts: 3,
        evidenceChanged: true,
        paidSendRecorded: false,
        unknownReservation: false,
      }),
    ).toBe('REASSESS_ADMISSION');
  });
});
