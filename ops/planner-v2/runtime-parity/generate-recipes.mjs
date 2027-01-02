import { readFileSync, writeFileSync } from 'node:fs';
const dir = 'ops/planner-v2/runtime-parity/';
const services = JSON.parse(readFileSync('ops/planner-v2/railway-certification/services.json'));
for (const service of Object.keys(services)) {
  const source = readFileSync(
    `ops/planner-v2/railway-certification/Dockerfile.${service}`,
    'utf8',
  ).replace(/\r\n/gu, '\n');
  let recipe = source
    .replace('ARG RAILWAY_GIT_COMMIT_SHA', 'ARG SOURCE_SHA')
    .replace('$RAILWAY_GIT_COMMIT_SHA', '$SOURCE_SHA')
    .replace(/^RUN node ops\/planner-v2\/railway-certification\/build-identity.mjs .*\n/mu, '')
    .replace('bootsy.release="M42A4_CANDIDATE"', 'bootsy.release="M42B2_RUNTIME_PARITY"');
  const command = /^CMD .+$/mu.exec(recipe)?.[0];
  if (!command) throw Error('RECIPE_CMD_REQUIRED');
  recipe = recipe.replace(
    command,
    (service === 'scheduler' ? 'ENV WATCHER_SCHEDULER_CONTRACT=RECOVERY_V1\n' : '') +
      (service === 'ai-worker' ? 'ENV WATCHER_AI_AUTOMATION_ENABLED=false\n' : '') +
      (service === 'worker' ? 'RUN sh /app/' + dir + 'install-worker-runtime.sh worker\n' : '') +
      'ARG SOURCE_SHA\nRUN node /app/' +
      dir +
      'build-identity.mjs ' +
      service +
      '\n' +
      command,
  );
  writeFileSync(dir + 'Dockerfile.' + service, recipe);
  writeFileSync(
    dir + 'Dockerfile.' + service + '.dockerignore',
    readFileSync(`ops/planner-v2/railway-certification/Dockerfile.${service}.dockerignore`),
  );
}
