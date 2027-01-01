export type WatcherScheduleReceipt =
  | { readonly status: 'SKIPPED'; readonly reason: 'POLICY_OR_WINDOW_NOT_ADMITTED' }
  | { readonly status: 'PASS'; readonly jobId: string; readonly inserted: boolean };

/** The SETOF admission RPC returns [] when policy/window admission is denied. */
export function parseWatcherScheduleReceipt(data: unknown): WatcherScheduleReceipt {
  if (Array.isArray(data) && data.length === 0) {
    return { status: 'SKIPPED', reason: 'POLICY_OR_WINDOW_NOT_ADMITTED' };
  }
  if (!Array.isArray(data) || data.length !== 1) {
    throw new Error('WATCHER_SCHEDULER_RECEIPT_INVALID');
  }
  const row: unknown = data[0];
  if (
    !row ||
    typeof row !== 'object' ||
    !('job_id' in row) ||
    typeof row.job_id !== 'string' ||
    !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/iu.test(row.job_id) ||
    !('inserted' in row) ||
    typeof row.inserted !== 'boolean'
  ) {
    throw new Error('WATCHER_SCHEDULER_RECEIPT_INVALID');
  }
  return { status: 'PASS', jobId: row.job_id, inserted: row.inserted };
}
