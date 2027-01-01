import { watcherScheduleWindow } from './watcher-scheduler-window';
import { parseWatcherScheduleReceipt } from './watcher-scheduler-receipt';
import { createLegacySupabaseClient } from '@compra-car/adapter-supabase';

const env = process.env;
const QA_URL = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
async function main() {
  if (env.APP_ENV !== 'qa' || env.SUPABASE_URL !== QA_URL)
    throw new Error('WATCHER_SCHEDULER_QA_ONLY');
  if (env.WATCHER_SCHEDULER_ENQUEUE_ENABLED !== 'true') {
    console.log(JSON.stringify({ status: 'PAUSED', writes: 0, aiCalls: 0 }));
    return;
  }
  if (!env.SUPABASE_SERVER_KEY?.trim()) throw new Error('WATCHER_SCHEDULER_CREDENTIALS_MISSING');
  if (env.WATCHER_SCHEDULER_CONTRACT === 'RECOVERY_V1') {
    const client = createLegacySupabaseClient({ url: QA_URL, serverKey: env.SUPABASE_SERVER_KEY });
    const { data, error } = await client.rpc('qa_watcher_schedule_tick');
    if (error) throw Error('WATCHER_SCHEDULER_ENQUEUE_FAILED');
    if (
      !data ||
      typeof data.status !== 'string' ||
      !Number.isSafeInteger(data.inserted) ||
      data.inserted < 0 ||
      data.inserted > 4 ||
      data.aiCalls !== 0
    )
      throw Error('WATCHER_SCHEDULER_RECEIPT_INVALID');
    console.log(JSON.stringify({ ...data, enqueueEnabled: true, contract: 'RECOVERY_V1' }));
    return;
  }
  let window: string;
  try {
    window = watcherScheduleWindow(new Date());
  } catch (error) {
    if (!(error instanceof Error) || error.message !== 'WATCHER_SCHEDULER_OUTSIDE_WINDOW')
      throw error;
    console.log(
      JSON.stringify({ status: 'SKIPPED', reason: 'OUTSIDE_WINDOW', writes: 0, aiCalls: 0 }),
    );
    return;
  }
  const client = createLegacySupabaseClient({ url: QA_URL, serverKey: env.SUPABASE_SERVER_KEY });
  const { data, error } = await client.rpc('watcher_enqueue_schedule_job', {
    p_source_id: 'motor1-br-pilot',
    p_window_utc: window,
  });
  if (error) throw new Error('WATCHER_SCHEDULER_ENQUEUE_FAILED');
  const result = parseWatcherScheduleReceipt(data);
  console.log(JSON.stringify({ ...result, window, source: 'motor1-br-pilot', aiCalls: 0 }));
}
main().catch((error) => {
  const code =
    error instanceof Error && /^WATCHER_SCHEDULER_[A-Z_]+$/.test(error.message)
      ? error.message
      : 'WATCHER_SCHEDULER_BLOCKED';
  console.error(code);
  process.exitCode = 1;
});
