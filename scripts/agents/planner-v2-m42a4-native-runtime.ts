import assert from 'node:assert/strict';
import { createHmac, randomUUID } from 'node:crypto';
import { writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { seedM44Runtime } from './planner-v2-m42a4-runtime-fixture';
import {
  seedM44NativeSources,
  restoreM44NativeReaders,
} from './planner-v2-m42a4-native-source-fixture';
import { certifyM44Outcomes } from './planner-v2-m42a4-outcome-certification';
import { certifyM44NativeHandoff } from './planner-v2-m42a4-native-certification';

type Sql = (query: string) => Promise<string>;
type Docker = (args: string[], input?: string) => Promise<string>;
interface NativeObligation {
  id: string;
  revision: number;
  entity: { kind: string; id: string };
  goal: string;
  decision: { state: string; capability?: string };
}
interface NativeJob {
  id: string;
  brand: string;
  status: string;
  binding?: { capability: string };
}
interface NativeState {
  cycle?: { phase: string };
  obligations: NativeObligation[];
  jobs: NativeJob[] | null;
  pending: number;
  outcomes?: { id: string; outcomeReceipt?: { verified: boolean; satisfiesCoverage: boolean } }[];
  reservations?: { job: string; status: string; maximum: number; actual: number }[];
  findings?: {
    id: string;
    type: string;
    subject: { mmvId?: string };
    contract: { revision: string; status: string; actions: string[] };
  }[];
}

/** Real entrypoint/adapters and SQL producers; external I/O is explicitly simulated on an internal network. */
export async function certifyM44NativeRuntime(
  sql: Sql,
  docker: Docker,
  postgres: string,
  guard: string,
) {
  const suffix = randomUUID().slice(0, 8),
    network = 'bootsy-m44-native-' + suffix;
  const image = process.env.M42A4_WORKER_IMAGE!;
  const commit = process.env.M42A4_SOURCE_SHA!;
  assert.ok(image && /^[a-f0-9]{40}$/u.test(commit), 'NATIVE_IMAGE_PIN_REQUIRED');
  const tracked: string[] = [];
  const startedAt = await sql('select clock_timestamp()');
  assert.ok(Number.isFinite(Date.parse(startedAt)), 'NATIVE_FIXTURE_CLOCK_REQUIRED');
  const secret = randomUUID() + randomUUID();
  const b64 = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const unsigned =
    b64({ alg: 'HS256', typ: 'JWT' }) +
    '.' +
    b64({ role: 'service_role', exp: Math.floor(Date.now() / 1000) + 3600 });
  const jwt = unsigned + '.' + createHmac('sha256', secret).update(unsigned).digest('base64url');
  const workers = [0, 1].map((n) => 'bootsy-m44-native-worker-' + suffix + '-' + n);
  const mount =
    'type=bind,source=' +
    fileURLToPath(new URL('./test/fixtures/planner-v2-m42a4-isolated-fetch.mjs', import.meta.url)) +
    ',target=/m44-isolated-fetch.mjs,readonly';
  const env = [
    'APP_ENV=qa',
    'SUPABASE_URL=https://shfsjyjxmgwnlexmdkcs.supabase.co',
    'SUPABASE_SERVER_KEY=' + jwt,
    'BOOTSY_PLANNER_AUTHORITY=V2',
    'BOOTSY_PLANNER_EPOCH=2',
    'BOOTSY_PLANNER_REQUIRE_EXPLICIT=true',
    'RAILWAY_GIT_COMMIT_SHA=' + commit,
    'BOOTSY_ISOLATED_REHEARSAL=M42A4_LOCAL_ONLY',
    'BOOTSY_ISOLATED_POSTGREST=http://rest:3000',
    'BOOTSY_ISOLATED_PROVIDER=http://provider:8080',
    'BOOTSY_ISOLATED_NATIVE_SOURCES=M44_REGISTERED_HTML_FIXTURE',
    'NODE_OPTIONS=--import=/m44-isolated-fetch.mjs',
    ...[
      'WATCHER',
      'BRAND_CONNECTOR',
      'MMV_DISCOVERY',
      'MODEL_YEAR',
      'SPEC_AGENT',
      'PRICE_AGENT',
    ].map((a) => 'OPENAI_' + a + '_API_KEY=fixture-isolated-no-external-access'),
  ].flatMap((e) => ['-e', e]);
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
      mount,
      ...env,
      image,
    ]);
    tracked.push(name);
  };
  const state = async (): Promise<NativeState> =>
    JSON.parse(
      await sql(`begin;set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';select jsonb_build_object(
    'authority',(select to_jsonb(c) from bootsy_authority.control c where singleton),
    'cycle',(select jsonb_build_object('phase',phase,'id',id) from bootsy_planner_v2.shadow_cycle where singleton),
    'pending',(select count(*) from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=o.event_id)),
    'obligations',(select jsonb_agg(jsonb_build_object('id',id,'revision',revision,'entity',entity_ref,'goal',goal,'decision',decision)) from bootsy_planner_v2.obligations where frame_id=(select id from bootsy_planner_v2.shadow_cycle where singleton)),
    'historicalProjectionRows',(select count(*) from bootsy_planner_v2.obligations where frame_id<>(select id from bootsy_planner_v2.shadow_cycle where singleton)),
    'jobs',(select jsonb_agg(jsonb_build_object('id',j.id,'brand',j.brand,'type',j.job_type,'status',j.status,'error',j.error,'provider',j.input->'provider','run',r.summary,'scope',j.input->'scope',
      'binding',(select to_jsonb(b) from bootsy_planner_v2.job_bindings b where b.job_id=j.id))) from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id where exists(select from bootsy_planner_v2.job_bindings b where b.job_id=j.id and b.created_at>=${"'" + startedAt + "'"}::timestamptz)),
    'findings',(select jsonb_agg(jsonb_build_object('id',f.id,'type',f.finding_type,'runId',f.run_id,'proposal',f.proposal,'subject',f.subject,'contract',public.qa_review_actionability('FINDING',f.id))) from public.agent_findings f where exists(select from public.agent_jobs j join bootsy_planner_v2.job_bindings b on b.job_id=j.id where j.run_id=f.run_id and b.created_at>=${"'" + startedAt + "'"}::timestamptz)),
    'outcomes',(select jsonb_agg(a) from jsonb_array_elements(public.qa_planner_v2_m3_snapshot()#>'{m43,attempts}') a where exists(select from bootsy_planner_v2.job_bindings b where b.job_id::text=a->>'id' and b.created_at>=${"'" + startedAt + "'"}::timestamptz)),
    'reservations',(select jsonb_agg(jsonb_build_object('id',id,'job',job_id,'status',status,'maximum',amount_usd,'actual',actual_cost_usd)) from public.agent_spend_reservations where job_id in(select job_id from bootsy_planner_v2.job_bindings where created_at>=${"'" + startedAt + "'"}::timestamptz)));commit;`),
    );
  try {
    // The operational guard is opened ONLY in this disposable database. The transport fault
    // holds next_ready until the real Worker has built its frame; it cannot admit or fabricate work.
    await seedM44Runtime(sql, { native: true });
    // Retain the original fixture assertion BEFORE replacing its stub with the native producer.
    // That stub's synthetic candidate must not be accepted by the subsequently restored real parser.
    const handoffContract = await certifyM44NativeHandoff(sql);
    // Retain earlier SQL-fixture identities as inactive history, not as current native input.
    // The four real existing product identities are inserted separately below; none is invented.
    await sql(`update public.catalog_mmvs set status='INACTIVE' where model_id in(
      select id from public.catalog_models where model in('Canonical model','Changed official identity') or model like 'Fixture Canonical %')
      or model='Canonical model' or model like 'Fixture Canonical %';
      update public.catalog_models set status='INACTIVE' where model in('Canonical model','Changed official identity') or model like 'Fixture Canonical %';`);
    const fixture = await seedM44NativeSources(sql);
    await certifyM44Outcomes(sql);
    await sql(guard);
    const { certifyM44PreparationDenials } =
      await import('./planner-v2-m42a4-preparation-certification');
    await certifyM44PreparationDenials(sql);
    const { certifyM44NativeScopes } = await import('./planner-v2-m42a4-scope-certification');
    const nativeScopes = await certifyM44NativeScopes(sql, true);
    const { certifyM44FipeRpc } = await import('./planner-v2-m42a4-fipe-rpc-certification');
    const fipeRpc = await certifyM44FipeRpc(sql);
    const { certifyM44IdentityScope } =
      await import('./planner-v2-m42a4-identity-scope-certification');
    const identityScopes = await certifyM44IdentityScope(sql, true);
    const { certifyM44FipeContext } = await import('./planner-v2-m42a4-fipe-context-certification');
    const fipeContext = await certifyM44FipeContext(sql, true);
    const { certifyM44BrandGate } = await import('./planner-v2-m42a4-brand-gate-certification');
    const brandGate = await certifyM44BrandGate(sql);
    const { installM44ReviewProjection } =
      await import('./planner-v2-m42a4-review-projection-certification');
    const reviewProjection = await installM44ReviewProjection(sql);
    // ONLY the disposable rehearsal uses the prepared validator as its operational gate.
    // The migration and real QA retain the unconditional closed assert_operational body.
    await sql(`create or replace function bootsy_planner_v2.assert_operational() returns bigint
      language plpgsql security definer set search_path='' as $isolated$
      begin return bootsy_planner_v2.validated_operational_epoch();end $isolated$;`);
    await restoreM44NativeReaders(sql);
    await sql("notify pgrst,'reload schema';");
    await docker(['network', 'create', '--internal', network]);
    await docker(['network', 'disconnect', 'none', postgres]);
    await docker(['network', 'connect', '--alias', 'pg', network, postgres]);
    const rest = 'bootsy-m44-native-rest-' + suffix;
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
    const provider = 'bootsy-m44-native-provider-' + suffix;
    const script = `const http=require('node:http'),crypto=require('node:crypto'); const docs=JSON.parse(Buffer.from(process.env.M44_DOCUMENTS,'base64').toString());let calls=0,admissionHeld=true;
      http.createServer((req,res)=>{let body='';req.on('data',c=>body+=c);req.on('end',()=>{
      const u=new URL(req.url,'http://provider');res.setHeader('Content-Type','application/json');
      if(u.pathname==='/phase'){if(req.method==='POST')admissionHeld=false;res.end(JSON.stringify({admissionHeld}));return;}
      if(u.pathname==='/manufacturer'){const target=new URL(u.searchParams.get('url'));if(target.pathname==='/robots.txt'){res.setHeader('Content-Type','text/plain');res.end('User-agent: *\\nAllow: /');return;}
        const d=docs.find(d=>d.url===target.href);if(!d){res.writeHead(404);res.end('{}');return;}res.setHeader('Content-Type','text/html; charset=utf-8');res.end(d.html);return;}
      if(u.pathname.startsWith('/fipe/')){res.end(JSON.stringify(u.pathname.endsWith('/brands')?['GWM','BAIC','KIA','JEEP','VOLKSWAGEN'].map((name,i)=>({name,code:String(i+1)})):[]));return;}
      if(req.method!=='POST'||u.pathname!=='/v1/responses'){res.writeHead(404);res.end('{}');return;}
      const wire=JSON.parse(body);if(wire.store!==false||Buffer.byteLength(body)>131072){res.writeHead(400);res.end('{}');return;}
      let answer='NONE',context=null; const input=JSON.stringify(wire);try{context=JSON.parse(wire.input);}catch{}
      if(input.includes('INSUFFICIENT_OFFICIAL_EVIDENCE'))answer='INSUFFICIENT_OFFICIAL_EVIDENCE';
      else if(input.includes('M44_HOLOGRAPHIC_GUIDANCE'))answer='M44_HOLOGRAPHIC_GUIDANCE';
      else if(input.includes('events'))answer='{"events":[]}';
      else if(Number.isInteger(context?.option?.year))answer='CONFIRM';
      const id=++calls;console.log(JSON.stringify({id,requestHash:crypto.createHash('sha256').update(body).digest('hex'),answer}));
      res.end(JSON.stringify({id:'resp_ISOLATED_NATIVE_'+id,model:wire.model,status:'completed',usage:{input_tokens:100,output_tokens:20,total_tokens:120},output:[{type:'message',content:[{type:'output_text',text:answer}]}]}));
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
      '-e',
      'M44_DOCUMENTS=' + Buffer.from(JSON.stringify(fixture.documents)).toString('base64'),
      image,
      '-e',
      script,
    ]);
    tracked.push(provider);
    await start(workers[0]!);
    let initial: Awaited<ReturnType<typeof state>>;
    const deadline = Date.now() + 420_000;
    do {
      await new Promise((r) => setTimeout(r, 2000));
      initial = await state();
      if (
        initial.cycle?.phase === 'COMPLETE' &&
        initial.obligations?.some((o) => o.decision.state === 'READY')
      )
        break;
    } while (Date.now() < deadline);
    await writeFile(
      new URL('../../.local-reports/m42a4/native-shadow.json', import.meta.url),
      JSON.stringify(initial, null, 2),
    );
    assert.ok(
      initial.obligations?.some((o) => o.decision.state === 'READY'),
      'NATIVE_REAL_READER_NO_READY_OBLIGATIONS',
    );
    assert.ok(!initial.jobs?.length, 'HELD_ADMISSION_MATERIALIZED_NATIVE_JOB');
    await docker(['stop', '-t', '2', workers[0]!]);
    // Existing PRODUCT obligations only; canonical aliases remain with their real MMV owner.
    // Never create a second obligation merely to force a legacy executor test.
    const products = initial.obligations.filter(
      (o) =>
        o.entity.kind === 'PRODUCT' &&
        ((o.entity.id === '1354' && o.goal === 'PRICE_RESEARCH') ||
          (o.entity.id === '1233' && o.goal === 'SPEC_RESEARCH')) &&
        o.decision.state === 'READY',
    );
    const admissions: unknown[] = [];
    for (const o of products) {
      const code = `import {createLegacySupabaseClient} from '/app/packages/adapter-supabase/src/client.ts';import {PlannerV2ReadinessAdapter} from '@compra-car/adapter-supabase/planner-v2-readiness';const c=createLegacySupabaseClient({url:process.env.SUPABASE_URL!,serverKey:process.env.SUPABASE_SERVER_KEY!});new PlannerV2ReadinessAdapter(c).materialize(${JSON.stringify(o.id)},${o.revision}).then(r=>console.log(JSON.stringify(r))).catch(e=>{console.error(e);process.exitCode=1});`;
      admissions.push(
        await docker([
          'run',
          '--rm',
          '--pull',
          'never',
          '--network',
          network,
          '--mount',
          mount,
          ...env,
          '--entrypoint',
          'pnpm',
          image,
          'exec',
          'tsx',
          '-e',
          code,
        ]),
      );
    }
    await docker([
      'exec',
      provider,
      'node',
      '-e',
      "fetch('http://localhost:8080/phase',{method:'POST'}).then(r=>{if(!r.ok)process.exitCode=1})",
    ]);
    await docker(['start', workers[0]!]);
    await start(workers[1]!);
    let final = initial;
    let humanDecision: unknown = null;
    const required = [
      'ENTITY_SOURCE_RESEARCH@V1',
      'existing-brand@V1',
      'existing-mmv@V1',
      'existing-my@V1',
      'existing-fipe@V1',
      'existing-price@V1',
      'existing-spec@V1',
      'EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1',
    ];
    const requiredBrands = ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN'];
    const executionDeadline = Date.now() + 1_200_000;
    do {
      await new Promise((r) => setTimeout(r, 3000));
      final = await state();
      if (final.jobs?.some((j) => j.status === 'FAILED')) break;
      const review = final.findings?.find(
        (f) =>
          f.type === 'NEW_PRODUCT_YEAR' &&
          f.contract?.revision === 'ACTIONABLE_REVIEW_V1' &&
          ['READY', 'HUMAN'].includes(f.contract.status) &&
          f.contract.actions.includes('ACCEPT') &&
          f.contract.actions.includes('REJECT'),
      );
      const humanObligation =
        review &&
        final.obligations.find(
          (o) =>
            o.goal === 'MY' &&
            o.entity.id === review.subject.mmvId &&
            o.decision.state === 'WAITING_HUMAN',
        );
      if (!humanDecision && review && humanObligation) {
        const actor = await sql(
          'select actor_id from public.qa_execution_policy_revisions order by version desc limit 1',
        );
        const code = `import {createLegacySupabaseClient,AgentPlatformSupabaseAdapter} from '@compra-car/adapter-supabase';const c=createLegacySupabaseClient({url:process.env.SUPABASE_URL!,serverKey:process.env.SUPABASE_SERVER_KEY!});new AgentPlatformSupabaseAdapter(c).addReview({findingId:${JSON.stringify(review.id)},decision:'REJECT',note:'Controlled isolated operational review; no catalog application',reviewedBy:${JSON.stringify(actor)}}).then(r=>console.log(JSON.stringify(r))).catch(e=>{console.error(e);process.exitCode=1});`;
        humanDecision = {
          findingId: review.id,
          obligation: humanObligation,
          gate: review.contract,
          result: await docker([
            'run',
            '--rm',
            '--pull',
            'never',
            '--network',
            network,
            '--mount',
            mount,
            ...env,
            '--entrypoint',
            'pnpm',
            image,
            'exec',
            'tsx',
            '-e',
            code,
          ]),
        };
      }
      const contracts = new Set(
        final.jobs?.filter((j) => j.status === 'COMPLETED').map((j) => j.binding?.capability),
      );
      if (
        required.every((c) => contracts.has(c)) &&
        requiredBrands.every((brand) =>
          final.jobs?.some(
            (j) =>
              j.brand === brand &&
              j.status === 'COMPLETED' &&
              j.binding?.capability === 'existing-fipe@V1',
          ),
        ) &&
        !final.obligations.some((o) => o.decision.state === 'READY') &&
        humanDecision !== null &&
        final.pending === 0 &&
        final.cycle?.phase === 'COMPLETE'
      )
        break;
    } while (Date.now() < executionDeadline);
    const completed = new Set(
      final.jobs?.filter((j) => j.status === 'COMPLETED').map((j) => j.binding?.capability),
    );
    const contractsComplete = required.every((c) => completed.has(c));
    const receipt = {
      version: 'M44_NATIVE_REAL_WORKER_PROGRESS_V1',
      certified: false,
      contractsComplete,
      required,
      requiredBrands,
      sourceSha: commit,
      imageId: await docker(['image', 'inspect', '--format', '{{.Id}}', image]),
      fixture,
      handoffContract,
      nativeScopes,
      fipeRpc,
      identityScopes,
      fipeContext,
      brandGate,
      reviewProjection,
      initial,
      humanDecision,
      admissions,
      final,
      providerLog: await docker(['logs', provider]),
      providerUsage: 'SIMULATED_LOCAL_HTTP_PROVIDER',
      externalProviderCalls: 0,
      qaConnections: 0,
    };
    await writeFile(
      new URL(
        '../../docs/agents/receipts/planner-v2-m42a4-native-runtime-progress.json',
        import.meta.url,
      ),
      JSON.stringify(receipt, null, 2) + '\n',
    );
    assert.ok(
      !final.jobs?.some((j) => j.status === 'FAILED'),
      'NATIVE_EXECUTOR_FAILED_SEE_PROGRESS_RECEIPT',
    );
    assert.ok(contractsComplete, 'NATIVE_CONTRACTS_INCOMPLETE');
    assert.ok(humanDecision, 'NATIVE_HUMAN_DECISION_MISSING');
    assert.ok(
      requiredBrands.every((brand) =>
        final.jobs?.some(
          (j) =>
            j.brand === brand &&
            j.status === 'COMPLETED' &&
            j.binding?.capability === 'existing-fipe@V1',
        ),
      ),
      'NATIVE_FIVE_BRAND_FIPE_INCOMPLETE',
    );
    assert.equal(final.pending, 0, 'NATIVE_FRONTIER_NOT_CONVERGED');
    assert.ok(
      !final.obligations.some((o) => o.decision.state === 'READY'),
      'NATIVE_CURRENT_FRAME_READY_NOT_PROCESSED',
    );
    assert.ok(
      final.jobs?.every((j) =>
        final.outcomes?.some(
          (o) => o.id === j.id && o.outcomeReceipt?.verified && !o.outcomeReceipt.satisfiesCoverage,
        ),
      ),
      'NATIVE_OUTCOME_NOT_VERIFIED',
    );
    assert.ok(
      final.reservations?.every(
        (r) =>
          r.status === 'COMPLETED' && Number(r.actual) > 0 && Number(r.actual) <= Number(r.maximum),
      ),
      'NATIVE_FINANCIAL_RECEIPT_INCOMPLETE',
    );
    const sends = receipt.providerLog
      .split('\n')
      .filter(Boolean)
      .map((line) => JSON.parse(line));
    assert.equal(
      new Set(sends.map((s) => s.requestHash)).size,
      sends.length,
      'NATIVE_REPEATED_PAID_EVIDENCE',
    );
    assert.equal(sends.length, final.reservations?.length, 'NATIVE_SEND_SETTLEMENT_COUNT_MISMATCH');
    receipt.certified = true;
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-native-runtime.json', import.meta.url),
      JSON.stringify(receipt, null, 2) + '\n',
    );
    return receipt;
  } finally {
    for (const name of tracked) {
      try {
        await writeFile(
          new URL('../../.tmp-' + name + '.log', import.meta.url),
          await docker(['logs', name]),
        );
      } catch {
        /* owned diagnostic */
      }
    }
    for (const name of [...tracked].reverse())
      try {
        await docker(['rm', '-f', name]);
      } catch {
        /* owned resources */
      }
    try {
      await docker(['network', 'disconnect', network, postgres]);
    } catch {
      /* startup */
    }
    try {
      await docker(['network', 'rm', network]);
    } catch {
      /* startup */
    }
  }
}
