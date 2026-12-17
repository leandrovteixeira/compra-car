import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseWatcherScheduleReceipt } from './watcher-scheduler-receipt.ts';

test('empty RPC row set indicates no admission, never success', () => {
  assert.throws(() => parseWatcherScheduleReceipt([]), /^Error: WATCHER_SCHEDULER_NO_ADMISSION$/);
});
test('inserted and idempotent existing receipts remain accepted', () => {
  for (const inserted of [true, false]) {
    const row = { job_id: 'test-id', inserted };
    assert.deepEqual(parseWatcherScheduleReceipt([row]), row);
    assert.deepEqual(parseWatcherScheduleReceipt(row), row);
  }
});
test('malformed receipts remain failures', () => {
  for (const value of [null, undefined, {}, [null], { job_id: 1, inserted: true }, { job_id: 'test-id', inserted: 'false' }]) {
    assert.throws(() => parseWatcherScheduleReceipt(value), /^Error: WATCHER_SCHEDULER_RECEIPT_INVALID$/);
  }
});
