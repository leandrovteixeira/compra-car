import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHmac, randomUUID } from 'node:crypto';
import { mkdir, mkdtemp, readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

type Docker = (args: string[], input?: string) => Promise<string>;
type Sql = (q: string) => Promise<string>;

/** Real Next HTTP action, GoTrue identity and PostgREST roles, in the caller-owned internal network. */
export async function certifyM44Web(
  sql: Sql,
  docker: Docker,
  network: string,
  image: string,
  secret: string,
  serviceJwt: string,
  commit: string,
  tracked: string[],
  token: { authority: 'V1' | 'V2' | 'DRAINING'; epoch: number } = { authority: 'V2', epoch: 2 },
) {
  const auth = 'bootsy-m44-auth-' + randomUUID().slice(0, 8),
    web = 'bootsy-m44-web-' + randomUUID().slice(0, 8);
  const gateway = 'bootsy-m44-gateway-' + randomUUID().slice(0, 8);
  const scratch = fileURLToPath(new URL('../../.local-reports/m42a4/', import.meta.url));
  await mkdir(scratch, { recursive: true });
  const tls = await mkdtemp(path.join(scratch, 'tls-'));
  const cert = path.join(tls, 'cert.pem'),
    key = path.join(tls, 'key.pem');
  execFileSync(
    process.platform === 'win32' ? 'C:\\Program Files\\Git\\usr\\bin\\openssl.exe' : 'openssl',
    [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-keyout',
      key,
      '-out',
      cert,
      '-days',
      '1',
      '-subj',
      '/CN=shfsjyjxmgwnlexmdkcs.supabase.co',
      '-addext',
      'subjectAltName=DNS:shfsjyjxmgwnlexmdkcs.supabase.co',
    ],
    { stdio: 'ignore' },
  );
  const probe = async (script: string, env: Record<string, string> = {}) =>
    docker([
      'run',
      '--rm',
      '--pull',
      'never',
      '--network',
      network,
      ...Object.entries(env).flatMap(([k, v]) => ['-e', k + '=' + v]),
      '--entrypoint',
      'node',
      image,
      '-e',
      script,
    ]);
  await docker([
    'run',
    '-d',
    '--pull',
    'never',
    '--name',
    auth,
    '--network',
    network,
    '--network-alias',
    'auth',
    '-e',
    'GOTRUE_API_HOST=0.0.0.0',
    '-e',
    'GOTRUE_API_PORT=9999',
    '-e',
    'API_EXTERNAL_URL=http://auth:9999',
    '-e',
    'GOTRUE_SITE_URL=http://web:3000',
    '-e',
    'GOTRUE_DB_DRIVER=postgres',
    '-e',
    'GOTRUE_DB_DATABASE_URL=postgres://postgres:local_disposable_only@pg:5432/postgres?sslmode=disable&search_path=auth',
    '-e',
    'GOTRUE_DB_NAMESPACE=auth',
    '-e',
    'GOTRUE_JWT_SECRET=' + secret,
    '-e',
    'GOTRUE_JWT_AUD=authenticated',
    '-e',
    'GOTRUE_JWT_ADMIN_ROLES=service_role',
    '-e',
    'GOTRUE_MAILER_AUTOCONFIRM=true',
    'public.ecr.aws/supabase/gotrue:v2.194.0',
  ]);
  tracked.push(auth);
  let ready = false;
  for (let n = 0; n < 40; n++) {
    try {
      await probe("fetch('http://auth:9999/health').then(r=>{if(!r.ok)process.exitCode=1})");
      ready = true;
      break;
    } catch {
      await new Promise((r) => setTimeout(r, 500));
    }
  }
  assert.equal(ready, true, 'GOTRUE_NOT_READY');
  const password = randomUUID() + randomUUID(),
    email = 'm44-' + randomUUID() + '@example.com';
  const anonUnsigned =
    Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url') +
    '.' +
    Buffer.from(
      JSON.stringify({ role: 'anon', exp: Math.floor(Date.now() / 1000) + 3600 }),
    ).toString('base64url');
  const anonJwt =
    anonUnsigned + '.' + createHmac('sha256', secret).update(anonUnsigned).digest('base64url');
  const session = JSON.parse(
    await probe(
      `(async()=>{const h={'Content-Type':'application/json',Authorization:'Bearer '+process.env.KEY};
  const u=await fetch('http://auth:9999/admin/users',{method:'POST',headers:h,body:JSON.stringify({email:process.env.EMAIL,password:process.env.PASSWORD,email_confirm:true,role:'authenticated'})});
  if(!u.ok)throw Error('CREATE_USER_'+u.status);const r=await fetch('http://auth:9999/token?grant_type=password',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:process.env.EMAIL,password:process.env.PASSWORD})});
  if(!r.ok)throw Error('LOGIN_'+r.status);console.log(JSON.stringify(await r.json()));})().catch(e=>{console.error(e.message);process.exitCode=1})`,
      { KEY: serviceJwt, EMAIL: email, PASSWORD: password },
    ),
  );
  assert.match(session.user.id, /^[a-f0-9-]{36}$/u);
  assert.equal(session.user.role, 'authenticated', 'GOTRUE_FIXTURE_ROLE_INVALID');
  if ((await sql("select to_regclass('public.account_access_grants') is not null")) !== 't')
    await sql(
      await readFile(
        new URL('./test/fixtures/planner-v2-m42a4-auth-read.sql', import.meta.url),
        'utf8',
      ),
    );
  await sql(`insert into public.profiles(id,role,status) values('${session.user.id}','admin','active');
  insert into public.account_access_grants(user_id,access_tier) values('${session.user.id}','admin');
  insert into public.products(id,brand,model,version,model_year,is_active) values(199999,'GWM','Existing Web fixture','Original',2027,true) on conflict(id) do nothing;
  notify pgrst,'reload schema';`);
  const gatewayScript = `const https=require('node:https'),http=require('node:http'),fs=require('node:fs');
   https.createServer({cert:fs.readFileSync('/cert.pem'),key:fs.readFileSync('/key.pem')},(req,res)=>{
    let target;if(req.url.startsWith('/auth/v1/'))target='http://auth:9999'+req.url.slice('/auth/v1'.length);
    else if(req.url.startsWith('/rest/v1/'))target='http://rest:3000'+req.url.slice('/rest/v1'.length);
    else{res.writeHead(404);res.end();return;}const proxy=http.request(target,{method:req.method,headers:req.headers},up=>{
      console.log(JSON.stringify({path:req.url.split('?')[0],status:up.statusCode}));
      let error='';if(up.statusCode>=400){up.on('data',b=>error+=b);up.on('end',()=>console.log(JSON.stringify({error:error.slice(0,1000)})));}
      res.writeHead(up.statusCode,up.headers);up.pipe(res);});proxy.on('error',()=>{res.writeHead(502);res.end();});req.pipe(proxy);
   }).listen(443,'0.0.0.0');`;
  await docker([
    'run',
    '-d',
    '--pull',
    'never',
    '--name',
    gateway,
    '--network',
    network,
    '--network-alias',
    'shfsjyjxmgwnlexmdkcs.supabase.co',
    '--mount',
    'type=bind,source=' + cert + ',target=/cert.pem,readonly',
    '--mount',
    'type=bind,source=' + key + ',target=/key.pem,readonly',
    '--entrypoint',
    'node',
    image,
    '-e',
    gatewayScript,
  ]);
  tracked.push(gateway);
  await docker([
    'run',
    '-d',
    '--pull',
    'never',
    '--name',
    web,
    '--network',
    network,
    '--network-alias',
    'web',
    '--mount',
    'type=bind,source=' + cert + ',target=/m44-cert.pem,readonly',
    '-e',
    'APP_ENV=qa',
    '-e',
    'SUPABASE_URL=https://shfsjyjxmgwnlexmdkcs.supabase.co',
    '-e',
    'SUPABASE_SERVER_KEY=' + serviceJwt,
    '-e',
    'NEXT_PUBLIC_SUPABASE_URL=https://shfsjyjxmgwnlexmdkcs.supabase.co',
    '-e',
    'NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=' + anonJwt,
    '-e',
    'BOOTSY_PLANNER_AUTHORITY=' + token.authority,
    '-e',
    'BOOTSY_PLANNER_EPOCH=' + token.epoch,
    '-e',
    'BOOTSY_PLANNER_REQUIRE_EXPLICIT=true',
    '-e',
    'RAILWAY_GIT_COMMIT_SHA=' + commit,
    '-e',
    'BOOTSY_ISOLATED_REHEARSAL=M42A4_LOCAL_ONLY',
    '-e',
    'BOOTSY_ISOLATED_POSTGREST=http://rest:3000',
    '-e',
    'BOOTSY_ISOLATED_AUTH=http://auth:9999',
    '-e',
    'NODE_EXTRA_CA_CERTS=/m44-cert.pem',
    '--entrypoint',
    'pnpm',
    image,
    '--filter',
    '@compra-car/web',
    'start',
  ]);
  tracked.push(web);
  ready = false;
  for (let n = 0; n < 40; n++) {
    try {
      await probe("fetch('http://web:3000/login').then(r=>{if(r.status>=500)process.exitCode=1})");
      ready = true;
      break;
    } catch {
      await new Promise((r) => setTimeout(r, 500));
    }
  }
  assert.equal(ready, true, 'NEXT_WEB_NOT_READY');
  const cookie =
    'sb-shfsjyjxmgwnlexmdkcs-auth-token=base64-' +
    Buffer.from(JSON.stringify(session)).toString('base64url');
  const command = randomUUID();
  const result = JSON.parse(
    await probe(
      `(async()=>{const input={identity:{brand:'GWM',model:process.env.MODEL},commandId:process.env.COMMAND};
  const send=async()=>{const r=await fetch('http://web:3000/api/admin/identities',{method:'POST',headers:{'Content-Type':'application/json',Cookie:process.env.COOKIE},body:JSON.stringify(input)});return {status:r.status,body:await r.json()};};
  console.log(JSON.stringify({first:await send(),replay:await send()}));})().catch(e=>{console.error(e.message);process.exitCode=1})`,
      {
        COOKIE: cookie,
        COMMAND: command,
        MODEL:
          token.authority === 'V2' && token.epoch === 2
            ? 'M44 Runtime Web'
            : 'M44 Runtime Web ' + token.authority + ' ' + token.epoch,
      },
    ),
  );
  assert.equal(
    result.first.status,
    200,
    JSON.stringify({ result, trace: await docker(['logs', gateway]) }),
  );
  assert.equal(result.replay.body.receipt.replayed, true, JSON.stringify(result));
  assert.equal(result.first.body.receipt.identityLevel, 'MM');
  const id = result.first.body.receipt.modelId;
  const events = Number(
    await sql(
      `select count(*) from bootsy_planner_v2.outbox where source_table='catalog_models' and source_key like '%${id}%'`,
    ),
  );
  assert.equal(events, 1, 'WEB_FACT_NOT_DEDUPLICATED');
  return {
    version: 'M44_NEXT_HTTP_V1',
    imageId: await docker(['image', 'inspect', '--format', '{{.Id}}', image]),
    auth: 'REAL_GOTRUE_V2_194',
    transport: 'INTERNAL_TLS_GATEWAY_WITH_EPHEMERAL_CA_NO_FETCH_PATCH',
    role: 'authenticated plus server-side service_role',
    authority: token.authority + '/' + token.epoch + '_ISOLATED',
    route: '/api/admin/identities',
    createdModelId: id,
    events,
    replay: result.replay.body.receipt.replayed,
    limitation:
      'Canonical MM Web action; FIPE server action and all publication actions require separate evidence.',
  };
}
