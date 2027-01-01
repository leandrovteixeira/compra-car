import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function installM44ReviewProjection(sql: (q: string) => Promise<string>) {
  if (
    (await sql(
      "select to_regprocedure('public.qa_review_readiness_tick(public.qa_execution_policy_revisions)') is null",
    )) === 't'
  ) {
    const capture = JSON.parse(
      await readFile(
        new URL('./test/fixtures/planner-v2-m42a4-worker-rpc-closure.json', import.meta.url),
        'utf8',
      ),
    );
    const root = capture.functions.find(
      (f: { name: string }) => f.name === 'qa_review_readiness_tick',
    );
    assert.ok(root, 'M44_REVIEW_PROJECTION_SOURCE_REQUIRED');
    await sql('set check_function_bodies=off;' + root.definition);
  }
  const before = await sql(
    "select pg_get_functiondef('public.qa_review_actionability(text,uuid)'::regprocedure)",
  ).catch(() => null);
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101220108_qa_planner_v2_m42a4_shared_review_projection.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  if (before !== null)
    assert.equal(
      await sql(
        "select pg_get_functiondef('public.qa_review_actionability(text,uuid)'::regprocedure)",
      ),
      before,
    );
  return {
    version: 'M44_SHARED_REVIEW_PROJECTION_SQL_V1',
    ddlInstalled: true,
    domainValidationUnchanged: before !== null,
    operationalProof: 'SEPARATE_NATIVE_WORKER_REQUIRED',
    qaConnections: 0,
  };
}
