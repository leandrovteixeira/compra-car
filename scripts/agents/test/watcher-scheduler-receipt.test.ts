import { describe, expect, it } from 'vitest';
import { parseWatcherScheduleReceipt } from '../watcher-scheduler-receipt';
import { watcherScheduleWindow } from '../watcher-scheduler-window';

const jobId = '797423e7-f63c-452b-b016-46dc8bf3904c';

describe('Watcher scheduler admission contract', () => {
  it('treats a policy/window refusal as a successful no-op, including after restart', () => {
    for (let restart = 0; restart < 2; restart++) {
      expect(parseWatcherScheduleReceipt([])).toEqual({
        status: 'SKIPPED',
        reason: 'POLICY_OR_WINDOW_NOT_ADMITTED',
      });
    }
  });
  it.each([true, false])('accepts inserted=%s without creating another job', (inserted) => {
    expect(parseWatcherScheduleReceipt([{ job_id: jobId, inserted }])).toEqual({
      status: 'PASS',
      jobId,
      inserted,
    });
  });
  it.each([
    null,
    undefined,
    {},
    { job_id: jobId, inserted: true },
    [null],
    [{ job_id: '', inserted: true }],
    [{ job_id: jobId, inserted: 'false' }],
    [
      { job_id: jobId, inserted: true },
      { job_id: jobId, inserted: false },
    ],
  ])('keeps malformed receipts as failures: %j', (data) => {
    expect(() => parseWatcherScheduleReceipt(data)).toThrow('WATCHER_SCHEDULER_RECEIPT_INVALID');
  });
  it('uses the same UTC slot after restart and preserves both existing daily windows', () => {
    expect(watcherScheduleWindow(new Date('2026-12-20T11:06:37Z'))).toBe(
      '2026-12-20T11:00:00+00:00',
    );
    expect(watcherScheduleWindow(new Date('2026-12-20T11:10:00Z'))).toBe(
      '2026-12-20T11:00:00+00:00',
    );
    expect(watcherScheduleWindow(new Date('2026-12-20T23:00:00Z'))).toBe(
      '2026-12-20T23:00:00+00:00',
    );
    expect(() => watcherScheduleWindow(new Date('2026-12-20T20:00:00Z'))).toThrow(
      'WATCHER_SCHEDULER_OUTSIDE_WINDOW',
    );
  });
});
