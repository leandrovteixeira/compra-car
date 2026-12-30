import { describe, expect, it, vi } from 'vitest';
import { drainWatcherSchedule } from '../watcher-schedule-drain';
describe('bounded natural Watcher queue recovery', () => {
  it('claims each job again through the shared gate and stops at four', async () => {
    let id = 0;
    const claim = vi.fn(async () => ++id),
      consume = vi.fn(async () => {});
    expect(await drainWatcherSchedule({ claim, consume })).toBe(4);
    expect(claim).toHaveBeenCalledTimes(4);
    expect(consume).toHaveBeenCalledTimes(4);
  });
  it('respects a concurrency/schedule denial between jobs', async () => {
    const claim = vi.fn().mockResolvedValueOnce('a').mockResolvedValueOnce(null);
    const consume = vi.fn(async () => {});
    expect(await drainWatcherSchedule({ claim, consume })).toBe(1);
    expect(consume).toHaveBeenCalledExactlyOnceWith('a');
  });
  it('does not repeat or skip a failed collection before its receipt is handled', async () => {
    const claim = vi.fn(async () => 'a'),
      consume = vi.fn(async () => {
        throw Error('SOURCE_UNAVAILABLE');
      });
    await expect(drainWatcherSchedule({ claim, consume })).rejects.toThrow('SOURCE_UNAVAILABLE');
    expect(claim).toHaveBeenCalledTimes(1);
  });
});
