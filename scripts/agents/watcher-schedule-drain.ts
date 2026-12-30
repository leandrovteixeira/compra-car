export async function drainWatcherSchedule<T>(
  steps: {
    claim(): Promise<T | null>;
    consume(job: T): Promise<void>;
  },
  maximumJobs = 4,
): Promise<number> {
  if (!Number.isInteger(maximumJobs) || maximumJobs < 1 || maximumJobs > 4)
    throw Error('WATCHER_CONSUMER_BOUND_INVALID');
  let processed = 0;
  while (processed < maximumJobs) {
    const job = await steps.claim();
    if (!job) break;
    await steps.consume(job);
    processed++;
  }
  return processed;
}
