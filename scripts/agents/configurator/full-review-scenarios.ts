import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, relative, isAbsolute } from 'node:path';
import {
  loadTrustedCompassOriginals,
  importTrustedCompassOriginals,
} from './trusted-compass-importer';
import { buildCompassMmvDiscovery } from './configurator-compass-mmv-discovery';
import {
  createAuthenticatedReviewClient,
  ingestTrustedCompassSource,
  importCompassReview,
  decideCompassReview,
  materializeCanonicalSpecReview,
  commitCanonicalSpecReview,
} from '@compra-car/adapter-supabase';
import type { LegacySupabaseClient as SupabaseClient } from '@compra-car/adapter-supabase';

type Tools = {
  sql: (input: string) => Promise<string>;
  docker: (args: string[], input?: string) => Promise<string>;
  name: string;
  authMigrationVersions: { version: string }[];
};
const q = (s: string) => "'" + s.replaceAll("'", "''") + "'";
function assert(ok: unknown, message: string): asserts ok {
  if (!ok) throw new Error(message);
}
export async function fullReviewScenarios({ sql, docker, name, authMigrationVersions }: Tools) {
  const network = name + '-net',
    auth = name + '-auth',
    rest = name + '-rest';
  const secret = randomBytes(48).toString('hex');
  const originalFetch = globalThis.fetch;
  let lastRpcFailure: unknown;
  const fixtureRoot = await mkdtemp(join(tmpdir(), 's27-full-source-'));
  try {
    const versions = authMigrationVersions;
    await sql(
      'alter role supabase_auth_admin login; alter role authenticator login;' +
        versions
          .map(
            (v) =>
              'insert into auth.schema_migrations(version) values(' +
              q(v.version) +
              ') on conflict do nothing;',
          )
          .join(''),
    );
    await docker([
      'run',
      '-d',
      '--name',
      auth,
      '--network',
      network,
      '-e',
      'GOTRUE_API_HOST=0.0.0.0',
      '-e',
      'GOTRUE_API_PORT=9999',
      '-e',
      'GOTRUE_DB_DRIVER=postgres',
      '-e',
      `GOTRUE_DB_DATABASE_URL=postgres://supabase_auth_admin@${name}:5432/postgres?sslmode=disable`,
      '-e',
      'GOTRUE_SITE_URL=http://localhost',
      '-e',
      'API_EXTERNAL_URL=http://localhost',
      '-e',
      'GOTRUE_JWT_SECRET=' + secret,
      '-e',
      'GOTRUE_JWT_EXP=3600',
      '-e',
      'GOTRUE_JWT_AUD=authenticated',
      '-e',
      'GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated',
      '-e',
      'GOTRUE_DISABLE_SIGNUP=false',
      '-e',
      'GOTRUE_MAILER_AUTOCONFIRM=true',
      'public.ecr.aws/supabase/gotrue:v2.194.0',
    ]);
    await docker([
      'run',
      '-d',
      '--name',
      rest,
      '--network',
      network,
      '-e',
      `PGRST_DB_URI=postgres://authenticator@${name}:5432/postgres`,
      '-e',
      'PGRST_DB_SCHEMAS=public',
      '-e',
      'PGRST_DB_ANON_ROLE=anon',
      '-e',
      'PGRST_JWT_SECRET=' + secret,
      'public.ecr.aws/supabase/postgrest:v14.14',
    ]);
    // Real HTTP over the internal network, transported through docker exec.
    // No host ports, external routes, mocked verification, or fabricated positive claims.
    globalThis.fetch = async (input, init) => {
      const url = new URL(
        typeof input === 'string' ? input : input instanceof URL ? input.href : input.url,
      );
      let target: string;
      if (url.hostname === 's27-local.test' && url.pathname.startsWith('/rest/v1/'))
        target = 'http://' + rest + ':3000' + url.pathname.slice('/rest/v1'.length) + url.search;
      else if (url.hostname === 's27-local.test' && url.pathname.startsWith('/auth/v1/'))
        target = 'http://' + auth + ':9999' + url.pathname.slice('/auth/v1'.length) + url.search;
      else if (url.hostname === auth || url.hostname === rest) target = url.href;
      else throw new Error('NONLOCAL_TEST_HTTP_DENIED');
      const headers = new Headers(init?.headers);
      const args = [
        'exec',
        '-i',
        name,
        'curl',
        '--silent',
        '--show-error',
        '--max-time',
        '10',
        '-w',
        '\n%{http_code}',
        '-X',
        init?.method ?? 'GET',
      ];
      for (const [key, value] of headers) args.push('-H', key + ': ' + value);
      const body = typeof init?.body === 'string' ? init.body : '';
      if (body) args.push('--data-binary', '@-');
      args.push(target);
      const raw = await docker(args, body);
      const separator = raw.lastIndexOf('\n');
      const status = Number(raw.slice(separator + 1));
      if (status >= 400 && url.pathname.includes('/rpc/')) {
        const error = JSON.parse(raw.slice(0, separator)) as { code?: string; message?: string };
        lastRpcFailure = { code: error.code, message: error.message };
      }
      return new Response(status === 204 ? null : raw.slice(0, separator), {
        status,
        headers: { 'Content-Type': 'application/json' },
      });
    };
    const authUrl = 'http://' + auth + ':9999',
      restUrl = 'http://' + rest + ':3000';
    async function ready(url: string) {
      for (let i = 0; i < 60; i++) {
        try {
          const r = await fetch(url);
          if (r.ok) return;
        } catch {}
        await new Promise((resolve) => setTimeout(resolve, 500));
      }
      throw new Error('LOCAL_AUTH_OR_REST_NOT_READY');
    }
    await ready(authUrl + '/health');
    await ready(restUrl + '/');
    const baseUrl = 'http://s27-local.test';
    const password = randomBytes(24).toString('hex') + 'aA1!';
    const signup = await fetch(authUrl + '/signup', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 's27-admin@example.test', password }),
    });
    const signed = (await signup.json()) as { user?: { id: string }; access_token?: string };
    if (!signup.ok || !signed.user?.id || !signed.access_token)
      throw new Error('LOCAL_AUTH_SIGNUP_FAILED');
    const token = signed.access_token,
      actor = signed.user.id;
    await sql(`update public.profiles set role='admin',status='active' where id=${q(actor)};`);
    const session = {
      auth: {
        getSession: async () => ({ data: { session: { access_token: token } }, error: null }),
        getUser: async (value: string) => {
          const response = await fetch(authUrl + '/user', {
            headers: { Authorization: 'Bearer ' + value },
          });
          return {
            data: { user: response.ok ? await response.json() : null },
            error: response.ok ? null : new Error('AUTH_REJECTED'),
          };
        },
      },
    } as unknown as SupabaseClient;
    // This client targets a local reverse proxy only: preserve the original bearer produced by GoTrue.
    const http = async (path: string, body: unknown, bearer = token) => {
      const response = await fetch(restUrl + path, {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + bearer, 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      });
      return { status: response.status, data: await response.json() };
    };
    const rpcClient = await createAuthenticatedReviewClient(
      session,
      { url: baseUrl, serverKey: 'local-test-only' },
      actor,
    );
    assert(
      (
        await http('/rpc/s27_import_compass_review', {
          p_source_run: '11111111-1111-4111-8111-111111111111',
          p_expected: [],
        })
      ).status >= 400,
      'DB gate allowed execution',
    );
    await sql('update s27_review_private.execution_gate set enabled=true;');
    let rejected = false;
    try {
      await createAuthenticatedReviewClient(
        session,
        { url: restUrl, serverKey: 'local-test-only' },
        '11111111-1111-4111-8111-111111111111',
      );
    } catch {
      rejected = true;
    }
    assert(rejected, 'Actor substitution passed');
    const bad = token.slice(0, -8) + 'invalid0';
    assert(
      (await http('/rpc/s27_import_compass_review', {}, bad)).status === 401,
      'Forged JWT accepted',
    );
    const payload = JSON.parse(Buffer.from(token.split('.')[1]!, 'base64url').toString()) as Record<
      string,
      unknown
    >;
    payload.sub = '11111111-1111-4111-8111-111111111111';
    const swapped = [
      token.split('.')[0],
      Buffer.from(JSON.stringify(payload)).toString('base64url'),
      token.split('.')[2],
    ].join('.');
    assert(
      (await http('/rpc/s27_import_compass_review', {}, swapped)).status === 401,
      'Tampered sub accepted',
    );
    const denied = await http('/agent_review_cases', {
      scope_key: 'forged',
      case_kind: 'MMV_AMBIGUOUS',
    });
    assert(
      denied.status === 401 || denied.status === 403,
      'Authenticated direct table write allowed',
    );
    assert(
      (await sql(
        "select has_function_privilege('authenticated','public.s27_ingest_compass_source(jsonb)','EXECUTE');",
      )) === 'f',
      'Browser can ingest raw source bundles',
    );
    assert(
      (await sql(
        "select has_function_privilege('service_role','public.s27_ingest_compass_source(jsonb)','EXECUTE');",
      )) === 't',
      'Trusted worker lost its narrow ingest capability',
    );
    console.log(
      'PASS real GoTrue session, verified original JWT, actor substitution, forged/tampered JWT and direct-table RLS/grants',
    );

    const observed = [
      ['675CA21', 'SPORT FLEX', 'ICE', null],
      ['675CD21', 'LONGITUDE FLEX', 'ICE', null],
      ['6751LZ1', 'BLACKHAWK HURRICANE FLEX', 'ICE', '4x4'],
      ['675CD01', 'LONGITUDE NIGHT EAGLE MHEV', 'MHEV', '4x2'],
      ['675CJ01', 'SERIE S MHEV', 'MHEV', '4x2'],
    ] as const;
    let fixtureCapture: unknown;
    function bundle(at: string) {
      const input = {
        schemaVersion: 'configurator-full-capture-v1',
        captures: observed.map(([mvs, trim, propulsion, drive]) => ({
          identity: {
            market: 'BR',
            brand: 'Jeep',
            model: 'Compass',
            modelYear: 2027,
            version: `COMPASS ${trim} 2027`,
          },
          manufacturerVersionCode: mvs,
          selectedTrimConfirmed: true,
          equipmentRefreshConfirmed: true,
          sourceUrl: 'https://www.jeep.com.br/compass/monte.html',
          equipmentSourceUrl: `https://part-service.k8s.fcalatam.com.br/v2/item?market=pt-BR&mvsCode=${mvs}&year=2027`,
          observedAt: at,
          equipmentLabels: [
            'MODEL YEAR 2027',
            `Câmbio automático de ${drive === '4x4' ? 9 : 6} marchas`,
            `Motor Turbo Flex ${drive === '4x4' ? 'Hurricane' : propulsion === 'MHEV' ? 'MHEV' : 'T270'}`,
          ],
        })),
      };
      const result = buildCompassMmvDiscovery(input, {
        brandActive: true,
        fipeRows: 0,
        predecessorProducts: [],
      });
      fixtureCapture = input;
      return {
        ...result,
        run: {
          ...result.run,
          runMode: 'VERIFIED_COMPASS_SERVER_IMPORT',
          input: {
            ...result.run.input,
            captureSha256: createHash('sha256').update(JSON.stringify(input)).digest('hex'),
            identitySha256: 'b'.repeat(64),
          },
        },
      };
    }
    const service = {
      rpc: async (fn: string, args: { p_bundle: unknown }) => {
        try {
          const text = await sql(
            `select public.${fn}(${q(JSON.stringify(args.p_bundle))}::jsonb);`,
          );
          return { data: JSON.parse(text), error: null };
        } catch (error) {
          return { data: null, error };
        }
      },
    } as unknown as SupabaseClient;
    const provisional = bundle(new Date(Date.now() - 300_000).toISOString());
    const captureBytes = JSON.stringify(fixtureCapture);
    const identityBytes = JSON.stringify({
      brandActive: true,
      fipeRows: 0,
      predecessorProducts: [],
    });
    await writeFile(join(fixtureRoot, 'capture.json'), captureBytes);
    await writeFile(join(fixtureRoot, 'identities.json'), identityBytes);
    await writeFile(
      join(fixtureRoot, 'compass-my2027-source.json'),
      JSON.stringify({
        capture: {
          file: 'capture.json',
          sha256: createHash('sha256').update(captureBytes).digest('hex'),
        },
        identities: {
          file: 'identities.json',
          sha256: createHash('sha256').update(identityBytes).digest('hex'),
        },
      }),
    );
    const first = await loadTrustedCompassOriginals(fixtureRoot);
    assert(first.run.id === provisional.run.id, 'Trusted loader changed original identity');
    await sql(
      "insert into public.brand_identities(market,canonical_name,canonical_key) values('BR','Jeep','jeep');",
    );
    await importTrustedCompassOriginals(service, fixtureRoot, true);
    await ingestTrustedCompassSource(service, first);
    const conflicting = bundle(new Date(Date.now() - 180_000).toISOString());
    const changed = conflicting.findings[0]!;
    const invalidSource = {
      ...conflicting,
      findings: conflicting.findings.map((f, i) =>
        i
          ? f
          : {
              ...changed,
              finding: {
                ...changed.finding,
                payload: {
                  ...changed.finding.payload,
                  structuredCandidate: {
                    ...(changed.finding.payload.structuredCandidate as object),
                    powertrainLabel: 'conflicting drivetrain',
                  },
                },
              },
            },
      ),
    };
    let sourceConflict = false;
    try {
      await ingestTrustedCompassSource(service, invalidSource);
    } catch {
      sourceConflict = true;
    }
    assert(sourceConflict, 'Conflicting source powertrain was ingested');
    assert(
      (await sql(`select count(*) from public.agent_runs where id=${q(conflicting.run.id)};`)) ===
        '0',
      'Failed source ingestion left partial rows',
    );
    const expected = observed.map(([mvs]) => ({
      scopeKey: `s27-compass:BR:Jeep:Compass:${mvs}:2027`,
      revision: 0,
      fingerprint: null,
    }));
    const cases = await importCompassReview(rpcClient, first.run.id, expected);
    assert(cases.length === 5, 'Not five persistent review cases');
    // Isolate RLS from table grants, using the same genuine HTTP user token.
    await sql('grant select,insert on public.agent_review_cases to authenticated;');
    try {
      const visible = await fetch(restUrl + '/agent_review_cases?select=id', {
        headers: { Authorization: 'Bearer ' + token },
      });
      assert(
        visible.ok && ((await visible.json()) as unknown[]).length === 0,
        'RLS exposed private review cases',
      );
      const deniedRow = await http('/agent_review_cases', {
        scope_key: 'rls-denied-fixture',
        case_kind: 'MMV_AMBIGUOUS',
        source_kind: 'AGENT_PLATFORM',
        source_ref: first.findings[0]!.finding.id,
        source_snapshot_fingerprint: 'rls-denied',
        source_observed_at: new Date().toISOString(),
      });
      assert(
        deniedRow.status === 403 && JSON.stringify(deniedRow.data).includes('row-level security'),
        'RLS allowed a write after explicit table grant',
      );
    } finally {
      await sql('revoke select,insert on public.agent_review_cases from authenticated;');
    }
    console.log('PASS real-JWT RLS SELECT filtering and INSERT denial independent of grants');
    const loadCases = async () =>
      JSON.parse(
        await sql(
          "select jsonb_agg(jsonb_build_object('caseId',id,'scopeKey',scope_key,'revision',revision,'fingerprint',source_snapshot_fingerprint) order by scope_key) from public.agent_review_cases where scope_key like 's27-compass:%';",
        ),
      ) as { caseId: string; scopeKey: string; revision: number; fingerprint: string }[];
    const queue = await loadCases();
    await importCompassReview(rpcClient, first.run.id, queue);
    const second = bundle(new Date(Date.now() - 120_000).toISOString());
    await ingestTrustedCompassSource(service, second);
    const revisions = await importCompassReview(rpcClient, second.run.id, queue);
    assert(
      revisions.every((c) => c.revision === 2),
      'New snapshots did not version existing cases',
    );
    assert(
      (await sql(
        "select count(*) from public.agent_review_cases where scope_key like 's27-compass:%';",
      )) === '5',
      'Duplicate cases',
    );
    const third = bundle(new Date(Date.now() - 60_000).toISOString());
    await ingestTrustedCompassSource(service, third);
    const sameRevision = await loadCases();
    const importRace = await Promise.allSettled([
      importCompassReview(rpcClient, third.run.id, sameRevision),
      importCompassReview(rpcClient, third.run.id, sameRevision),
    ]);
    assert(
      importRace.filter((r) => r.status === 'fulfilled').length === 1,
      'Concurrent snapshot import did not serialize',
    );
    let staleRejected = false;
    try {
      await importCompassReview(rpcClient, first.run.id, await loadCases());
    } catch {
      staleRejected = true;
    }
    assert(staleRejected, 'Old evidence promoted');
    let immutable = false;
    try {
      await sql(
        `update public.agent_findings set summary='tampered' where id=${q(first.findings[0]!.finding.id)};`,
      );
    } catch (error) {
      immutable = String(error).includes('S27_SEALED_SOURCE_IMMUTABLE');
    }
    assert(immutable, 'Original source was mutable');
    await sql(`update public.profiles set role='seller' where id=${q(actor)};`);
    const deniedActor = await http('/rpc/s27_import_compass_review', {
      p_source_run: third.run.id,
      p_expected: await loadCases(),
    });
    assert(
      JSON.stringify(deniedActor.data).includes('S27_ADMIN_REQUIRED'),
      'Seller executed review',
    );
    await sql(`update public.profiles set role='admin',status='disabled' where id=${q(actor)};`);
    const disabledActor = await http('/rpc/s27_import_compass_review', {
      p_source_run: third.run.id,
      p_expected: await loadCases(),
    });
    assert(
      JSON.stringify(disabledActor.data).includes('S27_ADMIN_REQUIRED'),
      'Disabled actor executed review',
    );
    await sql(`update public.profiles set status='active' where id=${q(actor)};`);
    console.log(
      'PASS cross-snapshot persistent deduplication, concurrent import, stale evidence, immutable originals and live profile authorization',
    );
    const item = (await loadCases())[0]!;
    const command = {
      caseId: item.caseId,
      revision: item.revision,
      fingerprint: item.fingerprint,
      idempotencyKey: 's27-real-review-001',
      decision: 'ACCEPT' as const,
      reasonCode: 'NEW_COMMERCIAL_VARIANT' as const,
    };
    const receipt = await decideCompassReview(rpcClient, command);
    assert(receipt.mmvId && /^[0-9a-f-]{36}$/.test(receipt.mmvId), 'No canonical UUID');
    const replay = await decideCompassReview(rpcClient, command);
    assert(replay.replayed, 'Idempotent replay failed');
    const handoff = JSON.parse(
      await sql(
        `select effect_receipt->'fipeHandoff' from public.agent_decision_events where idempotency_key='s27-real-review-001';`,
      ),
    );
    assert(handoff.mmvId === receipt.mmvId && handoff.allowPaidMy === false, 'Wrong FIPE UUID');
    assert((await sql('select count(*) from public.agent_jobs;')) === '0', 'Real job dispatched');
    const decisions = await Promise.allSettled([
      decideCompassReview(rpcClient, { ...command, decision: 'REJECT' }),
      decideCompassReview(rpcClient, { ...command, idempotencyKey: 's27-new-stale-001' }),
    ]);
    assert(
      decisions.every((d) => d.status === 'rejected'),
      'Replay or stale selection allowed',
    );
    const mmvs = [receipt.mmvId];
    for (const [index, c] of (await loadCases()).entries()) {
      if (c.caseId === item.caseId) continue;
      const next = await decideCompassReview(rpcClient, {
        ...command,
        caseId: c.caseId,
        revision: c.revision,
        fingerprint: c.fingerprint,
        idempotencyKey: 's27-real-review-' + index + '-other',
      });
      assert(next.mmvId, 'Missing sibling MMV receipt');
      mmvs.push(next.mmvId);
    }
    assert(new Set(mmvs).size === 5, 'Distinct MVS collapsed to one canonical MMV');
    // Real existing dispatcher, bounded to each confirmed UUID, entirely rolled back.
    for (const id of mmvs)
      await sql(
        'begin;' +
          `select public.qa_dispatch_fipe_my('Jeep',${q(id!)}::uuid,false);
      select public.qa_dispatch_fipe_my('Jeep',${q(id!)}::uuid,false);` +
          `do $test$ begin
        if (select count(*) from public.agent_jobs where job_type='FIPE_DISCOVERY')<>1
          or exists(select 1 from public.agent_jobs where job_type<>'FIPE_DISCOVERY'
            or input->>'mmvId'<>${q(id!)})
        then raise exception 'FIPE_TARGET_OR_DEDUP_FAILED'; end if;
      end $test$; rollback;`,
      );
    assert(
      (await sql('select count(*) from public.agent_jobs;')) === '0',
      'Rollback retained jobs',
    );
    console.log(
      'PASS all five individual MMV receipts and existing targeted FIPE dispatcher replay, rollback-only',
    );
    await sql(`insert into public.specs(id,group_name,equipment_group,spec_set,detail,code,type)
      values(11,'Fixture','Fixture','A','Camera A','S27_TEST_A','binary'),
        (12,'Fixture','Fixture','B','Camera B','S27_TEST_B','binary');`);
    async function seedSpecPair(label: string, target = 12) {
      const run = randomUUID(),
        op = randomUUID(),
        finding = randomUUID(),
        caseId = randomUUID();
      const opPrint = 'operator-' + op,
        canonicalPrint = 'canonical-' + finding;
      const evidence = { sourceUrl: 'https://www.jeep.com.br/compass/monte.html', text: label };
      const source =
        'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/import-engine-documents/agent-spec-inbox/synthetic-test.pdf';
      const proposal = {
        schemaVersion: 'canonical-spec-review-v1',
        links: [],
        aliases: [
          {
            selectionId: 'alias',
            specId: target,
            kind: 'binary',
            categoryKey: target === 11 ? 'A' : 'B',
            locale: 'pt-BR',
            sourceContextKey: 'GLOBAL',
            label,
            verified: true,
            conflict: false,
            evidence,
          },
        ],
      };
      await sql(`insert into public.agent_runs(id,agent_type,status,market,brand,run_mode,started_at,completed_at)
        values(${q(run)},'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep','OPERATOR_DOCUMENT_INBOX_REVIEW',now(),now());
        insert into public.agent_findings(id,run_id,finding_type,fingerprint,title,subject_key,proposal,payload,subject)
        values(${q(op)},${q(run)},'UNMATCHED_SPEC',${q(opPrint)},'Synthetic operator fixture',${q(op)},
          ${q(JSON.stringify({ reviewOnly: true, kind: 'binary', sourceLabel: label, rawValue: 'Sim' }))}::jsonb,
          jsonb_build_object('sourceAuthority','OPERATOR_UPLOADED_UNVERIFIED','sourceDocumentSha256',repeat('a',64),
            'sourceUrl',${q(source)},'sourcePage',1),'{}');
        insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
          values(gen_random_uuid(),${q(op)},'OPERATOR_DOCUMENT',${q(source)},${q(label)},${q(op)},
            jsonb_build_object('sourceSha256',repeat('a',64)),now());
        insert into public.agent_findings(id,run_id,finding_type,fingerprint,title,subject_key,proposal)
          values(${q(finding)},${q(run)},'SEMANTIC_SPEC_REVIEW',${q(canonicalPrint)},'Synthetic canonical fixture',
            ${q(finding)},${q(JSON.stringify(proposal))}::jsonb);
        update public.agent_findings set proposal=jsonb_set(proposal,'{aliases,0,evidenceHash}',
          to_jsonb(encode(sha256(convert_to((proposal->'aliases'->0->'evidence')::text,'UTF8')),'hex')))
          where id=${q(finding)};
        insert into public.agent_review_cases(id,scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at)
          values(${q(caseId)},${q('s27-full-spec:' + caseId)},'SPEC_AMBIGUOUS','AGENT_PLATFORM',${q(finding)},
            ${q(canonicalPrint)},now());`);
      return {
        op,
        caseId,
        operator: (action = 'LEARN') =>
          http('/rpc/s27_authenticated_operator_spec_review', {
            p_finding: op,
            p_fingerprint: opPrint,
            p_target_spec: 11,
            p_action: action,
            p_numeric_value: null,
            p_is_present: true,
            p_measurement_method: 'OEM_CATALOG',
          }),
        canonical: (action = 'LEARN') =>
          http('/rpc/s27_authenticated_spec_review', {
            p_case: caseId,
            p_revision: 1,
            p_fingerprint: canonicalPrint,
            p_idempotency: 'full-spec-' + caseId,
            p_action: action,
            p_alias: action === 'REJECT' ? null : 'alias',
          }),
      };
    }
    const conflictingPair = await seedSpecPair('Câmera de estacionamento 360 graus');
    const conflictRace = await Promise.all([
      conflictingPair.operator(),
      conflictingPair.canonical(),
    ]);
    assert(
      conflictRace.filter((r) => r.status < 300).length === 1,
      'Cross-RPC alias conflict did not serialize',
    );
    assert(
      conflictRace.some((r) => JSON.stringify(r.data).includes('S27_ALIAS_CONFLICT')),
      'Missing alias conflict rejection',
    );
    const samePair = await seedSpecPair('Faróis LED de projeção', 11);
    const sameRace = await Promise.all([samePair.operator(), samePair.canonical()]);
    assert(
      sameRace.every((r) => r.status < 300),
      'Same global target did not replay safely',
    );
    assert(
      (await sql(
        "select count(*) from public.spec_field_aliases where alias='Faróis LED de projeção';",
      )) === '1',
      'Duplicate learned alias',
    );
    const rejection = await seedSpecPair('Rejeitar equipamento sintético', 11);
    assert((await rejection.canonical('REJECT')).status < 300, 'Canonical REJECT failed');
    const unresolved = await seedSpecPair('Equipamento sem produto resolvido', 11);
    const product = Number(
      await sql(`insert into public.products(brand,model,version,model_year,mmv_id)
      values('Jeep','Compass','Synthetic target',2027,${q(receipt.mmvId!)}::uuid) returning id;`),
    );
    await sql(`update public.agent_findings set subject=jsonb_build_object('productId',${product},
      'modelYear',2027,'model','Compass','officialVersionLabel','Synthetic target') where id=${q(unresolved.op)};`);
    for (const action of ['LINK', 'BOTH']) {
      const result = await unresolved.operator(action);
      assert(
        result.status >= 400 &&
          JSON.stringify(result.data).includes('S27_COMPASS_PRODUCT_UNRESOLVED'),
        'Unresolved Compass target linked',
      );
    }
    assert(
      (await sql('select count(*) from public.product_specs;')) === '0',
      'Unresolved spec link persisted',
    );
    assert(
      (await sql('select count(*) from public.agent_operator_spec_value_bindings;')) === '0',
      'BOTH left partial binding',
    );
    assert(
      (await unresolved.operator('LEARN')).status < 300,
      'Global learning incorrectly required a product',
    );
    assert(
      (await sql('select count(*) from public.product_specs;')) === '0',
      'Global learning propagated product values',
    );
    const specSource = randomUUID(),
      specGroup = randomUUID(),
      specEvidence = randomUUID();
    const specLabel = 'Alerta de tráfego cruzado sintético';
    await sql(`insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
      started_at,completed_at) values(${q(specSource)},'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep',
      'configurator-browser-worker','VERIFIED_CONFIGURATOR_IMPORT','CONFIGURATOR-REVIEW-SOURCE-1',
      now()-interval '2 minutes',now());
      insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,subject)
      values(${q(specGroup)},${q(specSource)},'CONFIGURATOR_SEMANTIC_GROUP',${q(specGroup)},
        ${q('source-' + specGroup)},${q(specLabel)},'{}');
      insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
      values(${q(specEvidence)},${q(specGroup)},'CANONICAL_SPEC_ATTESTATION',
        'https://www.jeep.com.br/compass/monte.html',${q(specLabel)},${q(specEvidence)},
        jsonb_build_object('market','BR','brand','Jeep','model','Compass','modelYear',2027,
          'manufacturerVersionCode','675CA21','version','COMPASS SPORT FLEX 2027','conflict',false,
          'availability','STANDARD','corroborationUrl','https://www.jeep.com.br/compass/monte.html',
          'specCode','S27_TEST_A','kind','binary','value','STANDARD','reviewedAlias',${q(specLabel)}),
        now()-interval '1 minute');`);
    const staged = await materializeCanonicalSpecReview(rpcClient, specSource);
    assert(staged.created === 1, 'Spec source did not materialize a persistent case');
    let specCase = JSON.parse(
      await sql(`select jsonb_build_object('caseId',id,'revision',revision,
      'fingerprint',source_snapshot_fingerprint) from public.agent_review_cases
      where scope_key like 's27-spec:%';`),
    ) as { caseId: string; revision: number; fingerprint: string };
    await sql(
      `update public.agent_findings set summary='source changed after materialization' where id=${q(specGroup)};`,
    );
    let changedSourceRejected = false;
    try {
      await commitCanonicalSpecReview(rpcClient, {
        ...specCase,
        idempotencyKey: 'materialized-spec-learn',
        action: 'LEARN',
        aliasSelection: 'alias-' + specEvidence,
      });
    } catch {
      changedSourceRejected = true;
    }
    assert(changedSourceRejected, 'Changed original Spec source granted eligibility');
    const restaged = await materializeCanonicalSpecReview(rpcClient, specSource);
    assert(restaged.revised === 1, 'Changed Spec source did not advance the existing case');
    const freshCase = JSON.parse(
      await sql(`select jsonb_build_object('caseId',id,'revision',revision,
      'fingerprint',source_snapshot_fingerprint) from public.agent_review_cases
      where scope_key like 's27-spec:%';`),
    ) as typeof specCase;
    assert(
      freshCase.caseId === specCase.caseId && freshCase.revision === specCase.revision + 1,
      'Spec case was duplicated',
    );
    specCase = freshCase;
    const learned = await commitCanonicalSpecReview(rpcClient, {
      ...specCase,
      idempotencyKey: 'materialized-spec-learn',
      action: 'LEARN',
      aliasSelection: 'alias-' + specEvidence,
    });
    assert(learned.status === 'APPROVED', 'Materialized Spec learning failed');
    assert(
      (await sql('select count(*) from public.product_specs;')) === '0',
      'Materialized Spec propagated unresolved links',
    );
    console.log(
      'PASS authenticated persistent Spec materialization and source-hash-checked global LEARN',
    );
    await sql(`delete from auth.sessions where user_id=${q(actor)};`);
    const revoked = await http('/rpc/s27_import_compass_review', {
      p_source_run: third.run.id,
      p_expected: await loadCases(),
    });
    assert(
      JSON.stringify(revoked.data).includes('S27_AUTHENTICATED_SESSION_REQUIRED'),
      'Revoked session executed a review',
    );
    console.log(
      'PASS full-schema cross-RPC alias races, REJECT/LEARN, unresolved LINK/BOTH rollback and revoked session',
    );
    console.log(
      'PASS persistent Finding→Case→individual ACCEPT→real canonical MMV→durable UUID-only FIPE handoff, zero jobs',
    );
  } catch (error) {
    console.error('LOCAL_RPC_DIAGNOSTIC ' + JSON.stringify(lastRpcFailure));
    for (const container of [auth, rest]) {
      const logs = await docker(['logs', '--tail', '20', container]).catch(() => 'No service logs');
      console.error(logs.replaceAll(secret, '[redacted]').slice(-5000));
    }
    throw error;
  } finally {
    globalThis.fetch = originalFetch;
    await docker(['rm', '-f', auth, rest]).catch(() => {});
    const temporaryPath = relative(tmpdir(), fixtureRoot);
    if (
      !isAbsolute(temporaryPath) &&
      temporaryPath.startsWith('s27-full-source-') &&
      !temporaryPath.includes('..')
    )
      await rm(fixtureRoot, { recursive: true, force: true });
  }
}
