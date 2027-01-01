import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

/** Projection only: financial provenance takes precedence over executor text. */
export async function certifyM44Outcomes(sql: (q: string) => Promise<string>) {
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101193818_qa_planner_v2_m42a4_execution_outcome_contract.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const base = {
    version: 'BOUND_EXECUTION_CURRENT_READ_V1',
    status: 'COMPLETED',
    jobType: 'SPEC_INTELLIGENCE',
    inputProvider: 'flight-paid',
    runProvider: 'openai',
    paidSeen: true,
    paidConfirmed: true,
    runValid: true,
    runScopeValid: true,
    summary: { state: 'NO_MATCH' },
  };
  const cases = [
    { name: 'settled no match', input: base, verified: true, outcome: 'INSUFFICIENT_EVIDENCE' },
    {
      name: 'UNKNOWN precedence',
      input: { ...base, unknown: true },
      verified: false,
      reason: 'FINANCIAL_EXPOSURE_UNRESOLVED',
    },
    {
      name: 'unsettled send',
      input: { ...base, paidConfirmed: false },
      verified: false,
      reason: 'FINANCIAL_RECEIPT_NOT_CONFIRMED',
    },
    { name: 'scope mismatch', input: { ...base, runScopeValid: false }, verified: false },
    {
      name: 'typed infrastructure failure',
      input: {
        ...base,
        status: 'FAILED',
        paidSeen: false,
        failure: { version: 'RUNTIME_FAILURE_V1', failureClass: 'INFRASTRUCTURE_FAILURE' },
      },
      verified: true,
      outcome: 'INFRASTRUCTURE_FAILURE',
    },
    {
      name: 'untyped failure not trusted',
      input: {
        ...base,
        status: 'FAILED',
        paidSeen: false,
        failure: { failureClass: 'INFRASTRUCTURE_FAILURE' },
      },
      verified: false,
    },
    {
      name: 'unwritten review',
      input: { ...base, summary: { state: 'AWAITING_REVIEW' } },
      verified: false,
    },
    {
      name: 'persisted candidate',
      input: { ...base, summary: { state: 'AWAITING_REVIEW' }, findingWritten: true },
      verified: true,
      outcome: 'PARTIAL',
    },
    {
      name: 'native processing timeout',
      input: { ...base, summary: { state: 'REVIEW_ERROR', sqlstate: '57014' } },
      verified: true,
      outcome: 'TIMEOUT',
    },
    {
      name: 'secondary FIPE no match',
      input: {
        ...base,
        jobType: 'FIPE_DISCOVERY',
        inputProvider: 'parallelum',
        runProvider: 'parallelum-v2',
        paidSeen: false,
        summary: {
          aiCalls: 0,
          requests: 2,
          targets: 1,
          candidatesObserved: 0,
          valuationsObserved: 0,
        },
      },
      verified: true,
      outcome: 'INSUFFICIENT_EVIDENCE',
    },
    { name: 'COMPLETED alone', input: { ...base, summary: {} }, verified: false },
  ];
  for (const c of cases) {
    const result = JSON.parse(
      await sql(
        "select bootsy_planner_v2.classify_execution_outcome('" +
          JSON.stringify(c.input).replaceAll("'", "''") +
          "'::jsonb)",
      ),
    );
    assert.equal(result.verified, c.verified, c.name);
    if (c.outcome) assert.equal(result.outcome, c.outcome, c.name);
    if (c.reason) assert.equal(result.reason, c.reason, c.name);
    assert.equal(result.satisfiesCoverage, false, c.name);
  }
  return {
    version: 'M44_OUTCOME_CONTRACT_SQL_V1',
    cases: cases.length,
    coverageInferred: false,
    qaConnections: 0,
    providerCalls: 0,
    limitation: 'Classifier and snapshot DDL only; native Worker proof is a separate requirement.',
  };
}
