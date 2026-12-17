export function parseWatcherScheduleReceipt(data: unknown): { job_id: string; inserted: boolean } {
  // The admission RPC deliberately returns zero rows when no window is admitted.
  // Keep this a failure until the orchestrator/scheduler contract is reconciled.
  if (Array.isArray(data) && data.length === 0) {
    throw new Error('WATCHER_SCHEDULER_NO_ADMISSION');
  }
  const result = Array.isArray(data) ? data[0] : data;
  if (!result || typeof result.job_id !== 'string' || typeof result.inserted !== 'boolean') {
    throw new Error('WATCHER_SCHEDULER_RECEIPT_INVALID');
  }
  return { job_id: result.job_id, inserted: result.inserted };
}
