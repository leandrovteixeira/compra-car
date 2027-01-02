import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

/** Artifact/configuration inspection only. Never import application or agent modules. */
export function validateProfile(env) {
  const profile = `${env.BOOTSY_PLANNER_AUTHORITY}/${env.BOOTSY_PLANNER_EPOCH}`;
  if (
    env.BOOTSY_ARTIFACT_CERTIFICATION !== 'INERT_ONLY' ||
    env.BOOTSY_PLANNER_REQUIRE_EXPLICIT !== 'true' ||
    !['V1/1', 'DRAINING/2', 'V2/3', 'DRAINING/4', 'V1/5'].includes(profile) ||
    env.BOOTSY_CERT_EXPECTED_PROFILE !== profile
  )
    throw Error('ARTIFACT_PROFILE_REJECTED');
  for (const [key, value] of Object.entries(env)) {
    if (key.startsWith('RAILWAY_')) continue;
    if (
      /SUPABASE|OPENAI|DATABASE|TOKEN|SECRET|API_KEY|PASSWORD|NODE_OPTIONS/u.test(key) ||
      (typeof value === 'string' && /^https?:\/\//u.test(value))
    )
      throw Error('ARTIFACT_OPERATIONAL_ENV_REJECTED');
  }
  return profile;
}

export function runDiagnostic(env = process.env) {
  const profile = validateProfile(env);
  const identity = JSON.parse(
    readFileSync('/app/ops/planner-v2/railway-certification/identity.json', 'utf8'),
  );
  if (identity.sha !== env.RAILWAY_GIT_COMMIT_SHA) throw Error('ARTIFACT_SOURCE_MISMATCH');
  const argv = process.argv.slice(2);
  if (JSON.stringify(argv) !== JSON.stringify(identity.cmd)) throw Error('ARTIFACT_CMD_MISMATCH');
  const receipt = {
    event: 'BOOTSY_INERT_ARTIFACT_READY',
    identity,
    profile,
    expectedProfile: env.BOOTSY_CERT_EXPECTED_PROFILE,
    deploymentId: env.RAILWAY_DEPLOYMENT_ID,
    node: process.version,
    platform: `${process.platform}/${process.arch}`,
    cwd: process.cwd(),
    cmd: argv,
    agentsStarted: false,
    outboundConnectionsInitiated: 0,
    operationalVariablesPresent: false,
  };
  console.log(JSON.stringify(receipt));
  const server = createServer((_request, response) => {
    response.writeHead(200, { 'Content-Type': 'application/json' });
    response.end(JSON.stringify(receipt));
  });
  server.listen(Number(env.PORT ?? '3000'), '0.0.0.0');
  process.on('SIGTERM', () => server.close());
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) runDiagnostic();
