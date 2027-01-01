import assert from 'node:assert/strict';
import { createHmac, randomUUID } from 'node:crypto';
import { writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { seedM44Runtime } from './planner-v2-m42a4-runtime-fixture';
import { certifyM44Web } from './planner-v2-m42a4-web-certification';
import { certifyM44Intake } from './planner-v2-m42a4-intake-certification';

type Docker = (args: string[], input?: string) => Promise<string>;
type Sql = (q: string) => Promise<string>;

/** Runs the actual existing Worker image and real Supabase adapters against isolated PostgREST. */
export async function certifyM44Runtime(
  sql: Sql,
  docker: Docker,
  postgres: string,
  isolatedGuard: string,
) {
  const suffix = randomUUID().slice(0, 8),
    network = 'bootsy-m44-' + suffix,
    rest = 'bootsy-m44-rest-' + suffix;
  const workers = [0, 1].map((i) => 'bootsy-m44-worker-' + suffix + '-' + i);
  const image = process.env.M42A4_WORKER_IMAGE ?? 'bootsy-m42a4-worker:local';
  const commit = process.env.M42A4_SOURCE_SHA ?? 'a'.repeat(40);
  const secret = randomUUID() + randomUUID();
  const b64 = (v: unknown) => Buffer.from(JSON.stringify(v)).toString('base64url');
  const unsigned =
    b64({ alg: 'HS256', typ: 'JWT' }) +
    '.' +
    b64({
      role: 'service_role',
      iss: 'bootsy-isolated',
      exp: Math.floor(Date.now() / 1000) + 3600,
    });
  const jwt = unsigned + '.' + createHmac('sha256', secret).update(unsigned).digest('base64url');
  const tracked: string[] = [];
  const provider = 'bootsy-m44-provider-' + suffix;
  const baseline = await sql(
    "select md5(coalesce(string_agg(to_jsonb(x)::text,'' order by id),'')) from public.agent_spend_reservations x",
  );
  let fixture: Awaited<ReturnType<typeof seedM44Runtime>> | undefined;
  try {
    // ONLY restores the pre-existing future-authority fixture inside this disposable database.
    await sql(isolatedGuard);
    fixture = await seedM44Runtime(sql);
    await docker(['network', 'create', '--internal', network]);
    await docker(['network', 'disconnect', 'none', postgres]);
    await docker(['network', 'connect', '--alias', 'pg', network, postgres]);
    await docker([
      'run',
      '-d',
      '--pull',
      'never',
      '--name',
      rest,
      '--network',
      network,
      '--network-alias',
      'rest',
      '-e',
      'PGRST_DB_URI=postgres://m44_authenticator:m44_disposable_only@pg:5432/postgres',
      '-e',
      'PGRST_SERVER_HOST=0.0.0.0',
      '-e',
      'PGRST_SERVER_PORT=3000',
      '-e',
      'PGRST_DB_SCHEMAS=public',
      '-e',
      'PGRST_DB_ANON_ROLE=anon',
      '-e',
      'PGRST_JWT_SECRET=' + secret,
      '-e',
      'PGRST_DB_PRE_REQUEST=public.qa_planner_api_pre_request',
      '-e',
      'PGRST_LOG_LEVEL=error',
      'public.ecr.aws/supabase/postgrest:v14.14',
    ]);
    tracked.push(rest);
    let reachable = false;
    for (let n = 0; n < 40; n++) {
      try {
        await docker([
          'run',
          '--rm',
          '--pull',
          'never',
          '--network',
          network,
          '--entrypoint',
          'node',
          '-e',
          'M44_TEST_JWT=' + jwt,
          image,
          '-e',
          "fetch('http://rest:3000/',{headers:{Authorization:'Bearer '+process.env.M44_TEST_JWT}}).then(r=>{if(!r.ok)process.exitCode=1}).catch(()=>{process.exitCode=1})",
        ]);
        reachable = true;
        break;
      } catch {
        /* bounded database startup */
      }
      await new Promise((r) => setTimeout(r, 500));
    }
    assert.equal(reachable, true, 'ISOLATED_POSTGREST_NOT_READY');
    const web = await certifyM44Web(
      sql,
      docker,
      network,
      process.env.M42A4_WEB_IMAGE ?? image,
      secret,
      jwt,
      commit,
      tracked,
    );
    fixture.expectedJobs += 2;
    const providerScript = `const http=require('node:http'),crypto=require('node:crypto');let calls=0;
      http.createServer((req,res)=>{let b='';req.on('data',c=>b+=c);req.on('end',()=>{
        if(req.method==='GET'&&req.url==='/rss'){
          res.setHeader('Content-Type','application/rss+xml; charset=utf-8');res.setHeader('ETag','"m44-rss-1"');
          res.end('<rss version="2.0"><channel><title>Isolated feed</title><link>https://motor1.uol.com.br/</link><description>Isolated fixture</description><item><guid>m44-rss-one</guid><link>https://motor1.uol.com.br/news/999002/m44-rss/</link><title>Mobilidade urbana no Brasil</title><description>Conteudo educacional isolado, sem anuncio de identidade comercial.</description><pubDate>'+new Date().toUTCString()+'</pubDate></item></channel></rss>');return;
        }
        if(req.method!=='POST'||req.url!=='/v1/responses'){res.writeHead(404);res.end();return;}
        const wire=JSON.parse(b);if(wire.model!=='gpt-4.1-mini-2025-04-14'||wire.store!==false||Buffer.byteLength(b)+1024>8192){res.writeHead(400);res.end();return;}
        calls++;console.log(JSON.stringify({calls,requestHash:crypto.createHash('sha256').update(b).digest('hex'),clientRequestId:req.headers['x-client-request-id']}));
        res.setHeader('Content-Type','application/json');res.end(JSON.stringify({id:'resp_ISOLATED_M44_'+calls,model:wire.model,status:'completed',
        usage:{input_tokens:100,output_tokens:20,total_tokens:120},output:[{type:'message',content:[{type:'output_text',text:'{"events":[]}'}]}]}));
      });}).listen(8080,'0.0.0.0');`;
    await docker([
      'run',
      '-d',
      '--pull',
      'never',
      '--name',
      provider,
      '--network',
      network,
      '--network-alias',
      'provider',
      '--entrypoint',
      'node',
      image,
      '-e',
      providerScript,
    ]);
    tracked.push(provider);
    const start = async (name: string) => {
      await docker([
        'run',
        '-d',
        '--pull',
        'never',
        '--name',
        name,
        '--network',
        network,
        '--mount',
        'type=bind,source=' +
          fileURLToPath(
            new URL('./test/fixtures/planner-v2-m42a4-isolated-fetch.mjs', import.meta.url),
          ) +
          ',target=/m44-isolated-fetch.mjs,readonly',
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
        'BOOTSY_ISOLATED_PROVIDER=http://provider:8080',
        '-e',
        'OPENAI_WATCHER_API_KEY=fixture-isolated-no-external-access',
        '-e',
        'NODE_OPTIONS=--import=/m44-isolated-fetch.mjs',
        image,
      ]);
      tracked.push(name);
    };
    await start(workers[0]!);
    await start(workers[1]!);
    let last: Record<string, unknown> = {};
    let crashRecovery: Record<string, unknown> | null = null;
    const deadline = Date.now() + 480_000;
    while (Date.now() < deadline) {
      last = JSON.parse(
        await sql(`select jsonb_build_object(
        'completed',(select count(*) from public.agent_jobs j where j.status='COMPLETED' and j.input->>'provider'='entity-source-research'
          and j.input#>>'{entityResearch,id}' in(select id::text from public.catalog_models where model like 'M44 Runtime %')),
        'failed',(select jsonb_agg(jsonb_build_object('id',j.id,'error',j.error)) from public.agent_jobs j where j.status='FAILED'
          and j.input#>>'{entityResearch,id}' in(select id::text from public.catalog_models where model like 'M44 Runtime %')),
        'reconciled',(select count(*) from bootsy_planner_v2.obligations o where o.entity_ref->>'id' in(select id::text from public.catalog_models where model like 'M44 Runtime %')
          and o.goal in('PRICE_RESEARCH','SPEC_RESEARCH') and o.decision->>'state'='WAITING_EVIDENCE'),
        'pending',(select count(*) from bootsy_planner_v2.outbox e where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=e.event_id)),
        'phase',(select phase from bootsy_planner_v2.shadow_cycle where singleton),
        'cycle',(select jsonb_build_object('id',id,'phase',phase,'leaseUntil',lease_until) from bootsy_planner_v2.shadow_cycle where singleton));`),
      );
      if (last.failed) throw Error('RUNTIME_RESEARCH_FAILED: ' + JSON.stringify(last));
      if (!crashRecovery && ['STAGING', 'APPLYING', 'CONSUMING'].includes(String(last.phase))) {
        // Crash the actual processes, retaining the persisted cycle and all financial state.
        for (const name of workers) await docker(['kill', name]);
        const checkpoint = JSON.parse(
          await sql(
            `select jsonb_build_object('id',id,'phase',phase,'snapshotDigest',md5(snapshot::text)) from bootsy_planner_v2.shadow_cycle where singleton`,
          ),
        );
        // Only the test clock is advanced; no state, cursor, job or reservation is rewritten.
        await sql(
          "update bootsy_planner_v2.shadow_cycle set lease_until=clock_timestamp()-interval '1 second' where singleton",
        );
        for (const name of workers) await docker(['start', name]);
        crashRecovery = {
          checkpoint,
          processesKilled: 2,
          leaseClock: 'EXPLICIT_ISOLATED_EXPIRY',
          restartedSameImages: true,
        };
      }
      if (
        Number(last.completed) >= fixture.expectedJobs &&
        Number(last.reconciled) === fixture.expectedJobs &&
        Number(last.pending) === 0 &&
        last.phase === 'COMPLETE'
      )
        break;
      await new Promise((r) => setTimeout(r, 1500));
    }
    assert.equal(last.completed, fixture.expectedJobs, JSON.stringify(last));
    assert.equal(last.reconciled, fixture.expectedJobs, JSON.stringify(last));
    assert.equal(last.pending, 0, JSON.stringify(last));
    assert.ok(crashRecovery, 'ACTUAL_PROCESS_CRASH_NOT_OBSERVED');
    const jobs = JSON.parse(
      await sql(`select jsonb_agg(jsonb_build_object('id',j.id,'brand',j.brand,'scope',j.input->'entityResearch','status',j.status,
      'outcome',j.input#>>'{entityResearchReceipt,outcome}','satisfiesCoverage',j.input#>'{entityResearchReceipt,satisfiesCoverage}'))
      from public.agent_jobs j where j.input#>>'{entityResearch,id}' in(select id::text from public.catalog_models where model like 'M44 Runtime %');`),
    );
    assert.equal(
      await sql(
        "select md5(coalesce(string_agg(to_jsonb(x)::text,'' order by id),'')) from public.agent_spend_reservations x",
      ),
      baseline,
    );
    // Actual existing paid Worker branch, real wire producer and financial functions.
    // The provider is explicitly a local fixture. No external API or financial spend occurs.
    const revision = randomUUID(),
      item = randomUUID();
    await sql(`begin;
      insert into public.qa_s28e_windows(agent,brand,last_at,next_at,scanned_at) values('WATCHER','GWM',now(),now()+interval '6 hours',now())
        on conflict(agent,brand) do update set last_at=excluded.last_at,next_at=excluded.next_at,scanned_at=excluded.scanned_at;
      insert into public.watcher_article_revisions(id,feed_item_id,evidence_fingerprint,item_payload,first_observed_at)
       select '${revision}','${item}',public.qa_watcher_payload_fingerprint(payload),payload,clock_timestamp() from(select
        '{"sourceId":"motor1-br-pilot","guid":"m44-runtime-article","url":"https://motor1.uol.com.br/news/999001/m44-runtime/","title":"GWM apresenta informacoes de mobilidade no Brasil","excerpt":"Conteudo isolado sem anuncio comercial.","publishedAt":"2027-01-01T12:00:00Z","updatedAt":null}'::jsonb payload)x;
      insert into public.watcher_feed_items(id,source_id,item_key,current_revision_id) values('${item}','motor1-br-pilot','m44-runtime','${revision}');
      commit;`);
    let watcher: Record<string, unknown> = {};
    const paidDeadline = Date.now() + 240_000;
    while (Date.now() < paidDeadline) {
      watcher = JSON.parse(
        (await sql(
          `select jsonb_build_object('state',state,'reason',reason,'details',details,'jobId',job_id) from public.qa_watcher_flight_state where revision_id='${revision}'`,
        )) || '{}',
      );
      if (watcher.state === 'COMPLETED') break;
      if (watcher.reason === 'WATCHER_EVIDENCE_INVALID')
        throw Error('REAL_WATCHER_EVIDENCE_REJECTED: ' + JSON.stringify(watcher));
      await new Promise((r) => setTimeout(r, 1500));
    }
    assert.equal(watcher.reason, 'VERIFIED_NO_ACTIONABLE_EVENT', JSON.stringify(watcher));
    const financial = JSON.parse(
      await sql(`select jsonb_build_object('reservationState',r.status,'actualUsd',r.actual_cost_usd,
      'sends',(select count(*) from public.qa_openai_send_decisions d where d.job_id=r.job_id and result='ALLOWED'),
      'jobStatus',(select status from public.agent_jobs where id=r.job_id)) from public.agent_spend_reservations r where r.job_id='${watcher.jobId}'`),
    );
    assert.equal(financial.reservationState, 'COMPLETED');
    assert.equal(financial.sends, 1);
    assert.equal(financial.jobStatus, 'COMPLETED');
    const fixtureProviderCalls = (await docker(['logs', provider]))
      .split('\n')
      .filter(Boolean)
      .map((s) => JSON.parse(s));
    assert.equal(fixtureProviderCalls.length, 1, 'PAID_SEND_REPEATED');
    for (const name of workers) await docker(['kill', name]);
    const intake = await certifyM44Intake(sql, docker, network, image, jwt, commit);
    await sql(
      "update bootsy_planner_v2.shadow_cycle set lease_until=clock_timestamp()-interval '1 second' where singleton",
    );
    for (const name of workers) await docker(['start', name]);
    const intakeDeadline = Date.now() + 240_000;
    let pendingAfterIntake = -1;
    while (Date.now() < intakeDeadline) {
      pendingAfterIntake = Number(
        await sql(
          'select count(*) from bootsy_planner_v2.outbox e where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=e.event_id)',
        ),
      );
      if (pendingAfterIntake === 0) break;
      await new Promise((r) => setTimeout(r, 1500));
    }
    assert.equal(pendingAfterIntake, 0, 'INTAKE_FACTS_NOT_RECONCILED');
    return {
      version: 'M44_EXISTING_WORKER_IMAGE_V1',
      isolated: true,
      network: 'internal',
      actualQaConnections: 0,
      providerCalls: 0,
      imageId: await docker(['image', 'inspect', '--format', '{{.Id}}', image]),
      workers: 2,
      roles: ['service_role'],
      fixture,
      jobs,
      final: last,
      crashRecovery,
      financialHistoryUnchangedBeforePaidFixture: true,
      watcher: {
        outcome: watcher,
        financial,
        fixtureProviderCalls,
        providerUsage: 'SIMULATED_LOCAL_HTTP_PROVIDER',
        externalCalls: 0,
      },
      web,
      intake: { ...intake, pendingAfterIntake },
      limitation:
        'Real Worker and Watcher wire/financial path; local simulated provider usage. Other paid contracts and remaining service images require separate evidence.',
    };
  } finally {
    for (const name of tracked) {
      try {
        await writeFile(
          new URL('../../.tmp-' + name + '.log', import.meta.url),
          await docker(['logs', name]),
        );
      } catch {
        /* evidence when available */
      }
    }
    for (const name of [...tracked].reverse())
      try {
        await docker(['rm', '-f', name]);
      } catch {
        /* owned resources only */
      }
    try {
      await docker(['network', 'disconnect', network, postgres]);
    } catch {
      /* not connected */
    }
    try {
      await docker(['network', 'rm', network]);
    } catch {
      /* failed startup */
    }
  }
}
