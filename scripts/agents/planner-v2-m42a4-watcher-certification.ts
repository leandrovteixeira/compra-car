import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

export async function certifyM44Watcher(sql: (q: string) => Promise<string>) {
  const guardBefore = await sql(
    "select md5(pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure))",
  );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-watcher-schema.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-watcher-originals.sql', import.meta.url),
      'utf8',
    ),
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101154203_qa_planner_v2_m42a4_watcher_ledger.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const revision = randomUUID(),
    item = randomUUID();
  const result = await sql(`begin;
  insert into public.watcher_article_revisions(id,feed_item_id,evidence_fingerprint,item_payload,first_observed_at)
   select '${revision}','${item}',public.qa_watcher_payload_fingerprint(payload),payload,clock_timestamp() from(select
    '{"sourceId":"motor1-br-pilot","guid":"m44-isolated-article","url":"https://motor1.uol.com.br/news/999000/m44-isolated/","title":"GWM apresenta informacoes de mobilidade no Brasil","excerpt":"Conteudo isolado de teste, sem anuncio de versao comercial.","publishedAt":"2027-01-01T12:00:00Z","updatedAt":null}'::jsonb payload)x;
  insert into public.watcher_feed_items(id,source_id,item_key,current_revision_id) values('${item}','motor1-br-pilot','m44-isolated','${revision}');
  select jsonb_build_object('scopes',(select count(*) from bootsy_planner_v2.watcher_scopes()),
   'candidate',(select candidate from bootsy_planner_v2.watcher_scopes() where brand='GWM'),
   'guard',md5(pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure)));rollback;`);
  const proof = JSON.parse(result.split('\n').at(-1)!);
  assert.equal(proof.scopes, 5);
  assert.equal(proof.candidate.revisionId, revision);
  assert.equal(proof.guard, guardBefore);
  await assert.rejects(
    sql(`select public.qa_planner_v2_materialize('${randomUUID()}',1)`),
    /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
  );
  assert.ok(proof.candidate.usd > 0 && proof.candidate.usd <= 0.005);
  return {
    version: 'M44_WATCHER_SOURCE_V1',
    isolated: true,
    scopes: proof.scopes,
    articleRevision: revision,
    sourceFingerprint: proof.candidate.sourceFingerprint,
    requestHash: proof.candidate.hash,
    maximumUsd: proof.candidate.usd,
    authority: 'SECONDARY_INVESTIGATION_ONLY',
    operationalGuardClosed: true,
    jobs: 0,
    reservations: 0,
    sends: 0,
    limitation:
      'Real candidate/ledger adapter; provider execution is certified separately in the Worker image.',
  };
}
