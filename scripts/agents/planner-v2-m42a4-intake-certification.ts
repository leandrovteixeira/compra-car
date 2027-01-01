import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { randomUUID } from 'node:crypto';
import { createWatcherArticleObservation } from '@compra-car/core/agents';

type Docker = (args: string[], input?: string) => Promise<string>;
type Sql = (q: string) => Promise<string>;
const lit = (s: string) => "'" + s.replaceAll("'", "''") + "'";

/** Existing scheduler and consumer entrypoints. Source transport alone is a declared fixture. */
export async function certifyM44Intake(
  sql: Sql,
  docker: Docker,
  network: string,
  image: string,
  jwt: string,
  commit: string,
) {
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-watcher-read.sql', import.meta.url),
      'utf8',
    ),
  );
  // Complete the structural article fixture to the real adapter read contract.
  const articles = JSON.parse(
    await sql(
      "select coalesce(jsonb_agg(to_jsonb(r)),'[]') from public.watcher_article_revisions r",
    ),
  );
  for (const r of articles) {
    const observation = createWatcherArticleObservation(r.item_payload, r.first_observed_at),
      article = randomUUID();
    await sql(`insert into public.watcher_articles(id,canonical_url,canonicalization_version,first_seen_at,last_seen_at) values('${article}',${lit(r.item_payload.url)},'article-url/1',${lit(r.first_observed_at)},${lit(r.first_observed_at)});
   update public.watcher_article_revisions set article_id='${article}' where id='${r.id}';
   update public.watcher_feed_items set article_id='${article}',item_key=${lit(observation.itemKey)},guid=${lit(r.item_payload.guid)},current_observed_at=${lit(r.first_observed_at)},first_seen_at=${lit(r.first_observed_at)},last_seen_at=${lit(r.first_observed_at)} where current_revision_id='${r.id}'`);
    assert.equal(observation.evidenceFingerprint, r.evidence_fingerprint);
  }
  await sql(`update public.watcher_sources set feed_url='https://motor1.uol.com.br/rss/news/all/',
   definition=jsonb_set(definition,'{feedUrl}','"https://motor1.uol.com.br/rss/news/all/"'),
   settings=jsonb_set(settings,'{requestUrl}','"https://motor1.uol.com.br/rss/news/all/"') where id='motor1-br-pilot';
  alter table public.watcher_schedule_jobs alter column status set default 'QUEUED';
  alter table public.watcher_schedule_jobs alter column created_at set default now();
  create unique index if not exists m44_schedule_window on public.watcher_schedule_jobs(source_id,window_utc);
  grant execute on function public.watcher_query(text,text,integer,integer) to service_role;
  notify pgrst,'reload schema';`);
  const env = [
    '-e',
    'APP_ENV=qa',
    '-e',
    'SUPABASE_URL=https://shfsjyjxmgwnlexmdkcs.supabase.co',
    '-e',
    'SUPABASE_SERVER_KEY=' + jwt,
    '-e',
    'BOOTSY_PLANNER_AUTHORITY=V2',
    '-e',
    'BOOTSY_PLANNER_EPOCH=2',
    '-e',
    'BOOTSY_PLANNER_REQUIRE_EXPLICIT=true',
    '-e',
    'RAILWAY_GIT_COMMIT_SHA=' + commit,
    '-e',
    'BOOTSY_ISOLATED_REHEARSAL=M42A4_LOCAL_ONLY',
    '-e',
    'BOOTSY_ISOLATED_POSTGREST=http://rest:3000',
    '-e',
    'NODE_OPTIONS=--import=/m44-isolated-fetch.mjs',
  ];
  const mount = [
    '--mount',
    'type=bind,source=' +
      fileURLToPath(
        new URL('./test/fixtures/planner-v2-m42a4-isolated-fetch.mjs', import.meta.url),
      ) +
      ',target=/m44-isolated-fetch.mjs,readonly',
  ];
  const serviceImages: Record<string, string> = {
    'watcher-scheduler-cli.ts': process.env.M42A4_SCHEDULER_IMAGE ?? image,
    'watcher-schedule-consumer-cli.ts': process.env.M42A4_CONSUMER_IMAGE ?? image,
    'watcher-ai-automation-cli.ts': process.env.M42A4_AI_IMAGE ?? image,
  };
  const run = (script: string, extra: string[] = [], args: string[] = []) =>
    docker([
      'run',
      '--rm',
      '--pull',
      'never',
      '--network',
      network,
      ...mount,
      ...env,
      ...extra,
      '--entrypoint',
      'pnpm',
      serviceImages[script]!,
      '--filter',
      '@compra-car/agents',
      'exec',
      'tsx',
      script,
      ...args,
    ]);
  const before = JSON.parse(
    await sql(
      "select jsonb_build_object('jobs',(select count(*) from public.watcher_schedule_jobs),'revisions',(select count(*) from public.watcher_article_revisions),'agentJobs',(select count(*) from public.agent_jobs))",
    ),
  );
  const scheduler = await run('watcher-scheduler-cli.ts', [
    '-e',
    'WATCHER_SCHEDULER_ENQUEUE_ENABLED=true',
    '-e',
    'WATCHER_SCHEDULER_CONTRACT=RECOVERY_V1',
  ]);
  assert.match(scheduler, /"status":"ADMITTED"/u);
  const replay = await run('watcher-scheduler-cli.ts', [
    '-e',
    'WATCHER_SCHEDULER_ENQUEUE_ENABLED=true',
    '-e',
    'WATCHER_SCHEDULER_CONTRACT=RECOVERY_V1',
  ]);
  assert.match(replay, /"inserted":0/u);
  const consumer = await run(
    'watcher-schedule-consumer-cli.ts',
    ['-e', 'BOOTSY_ISOLATED_FEED=M44_RSS_TRANSPORT_FIXTURE'],
    ['--once'],
  );
  assert.match(consumer, /"status":"PASS"/u);
  const ai = await run(
    'watcher-ai-automation-cli.ts',
    [
      '-e',
      'WATCHER_AI_PROJECT_REF=shfsjyjxmgwnlexmdkcs',
      '-e',
      'WATCHER_AI_AUTOMATION_ENABLED=false',
    ],
    ['--once'],
  );
  assert.match(ai, /"status":"PAUSED"/u);
  await assert.rejects(
    run(
      'watcher-ai-automation-cli.ts',
      [
        '-e',
        'WATCHER_AI_PROJECT_REF=shfsjyjxmgwnlexmdkcs',
        '-e',
        'WATCHER_AI_AUTOMATION_ENABLED=true',
      ],
      ['--once'],
    ),
    /WATCHER_AI_LEGACY_EXECUTION_FORBIDDEN/u,
  );
  const after = JSON.parse(
    await sql(
      "select jsonb_build_object('jobs',(select count(*) from public.watcher_schedule_jobs),'revisions',(select count(*) from public.watcher_article_revisions),'agentJobs',(select count(*) from public.agent_jobs),'completed',(select count(*) from public.watcher_schedule_jobs where status='COMPLETED'))",
    ),
  );
  assert.equal(after.jobs, before.jobs + 1);
  assert.equal(after.revisions, before.revisions + 1);
  assert.equal(after.agentJobs, before.agentJobs);
  assert.equal(after.completed, 1);
  return {
    version: 'M44_INTAKE_PROCESSES_V1',
    imageIds: await Promise.all(
      Object.entries(serviceImages).map(async ([entrypoint, tag]) => ({
        entrypoint,
        imageId: await docker(['image', 'inspect', '--format', '{{.Id}}', tag]),
      })),
    ),
    authority: 'V2/2_ISOLATED',
    before,
    after,
    scheduler,
    replay,
    consumer,
    ai,
    limitation:
      'Actual entrypoints/PostgREST/parser/persistence. RSS DNS/TLS transport is explicitly simulated; no production TLS certification is inferred.',
  };
}
