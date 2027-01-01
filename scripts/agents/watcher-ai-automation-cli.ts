import { configuredPlannerAuthority } from '@compra-car/core/planner-authority';

/** Compatibility process only. Paid Watcher analysis belongs to the existing Flight Worker. */
async function main() {
  if (process.argv.length !== 3 || process.argv[2] !== '--once')
    throw Error('WATCHER_AI_WORKER_MANUAL_MODE_REQUIRED');
  const env = process.env;
  if (
    env.APP_ENV !== 'qa' ||
    env.SUPABASE_URL !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' ||
    env.WATCHER_AI_PROJECT_REF !== 'shfsjyjxmgwnlexmdkcs'
  )
    throw Error('WATCHER_AI_QA_ONLY');
  const authority = configuredPlannerAuthority(
    env.BOOTSY_PLANNER_AUTHORITY,
    env.BOOTSY_PLANNER_EPOCH,
    env.BOOTSY_PLANNER_REQUIRE_EXPLICIT === 'true',
  );
  if (env.WATCHER_AI_AUTOMATION_ENABLED === 'true')
    throw Error('WATCHER_AI_LEGACY_EXECUTION_FORBIDDEN');
  console.log(
    JSON.stringify({
      status: 'PAUSED',
      authority: authority.authority,
      epoch: authority.epoch,
      aiCalls: 0,
      executionOwner: 'WATCHER_FLIGHT_V1_EXISTING_WORKER',
    }),
  );
}
main().catch((error) => {
  const code =
    error instanceof Error && /^(WATCHER_AI|PLANNER_AUTHORITY)_[A-Z_]+$/u.test(error.message)
      ? error.message
      : 'WATCHER_AI_WORKER_BLOCKED';
  console.error(code);
  process.exitCode = 1;
});
