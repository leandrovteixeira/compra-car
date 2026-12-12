import { runLaunchMyJob } from './run-launch-my';
import { runModelYearCli } from './run-model-year';

type Job = Readonly<{
  id: string;
  brand: string;
  market: string;
  input: Readonly<{ mmvId?: string; parentRunId?: string }>;
}>;

/** Reuse is the existing zero-provider MY path, never the paid launch lookup. */
export async function runModelYearJob(
  job: Job,
  env: Readonly<Record<string, string | undefined>>,
  log: (line: string) => void,
  dependencies = { launch: runLaunchMyJob, reuse: runModelYearCli },
): Promise<string | null> {
  if (!job.input.parentRunId) {
    return dependencies.launch(
      { jobId: job.id, brand: job.brand, mmvId: job.input.mmvId },
      env,
      log,
    );
  }
  if (job.market !== 'BR') throw new Error('MODEL_YEAR_PARENT_MMV_SCOPE_MISMATCH');
  const lines: string[] = [];
  const code = await dependencies.reuse(
    [
      '--brand',
      job.brand,
      '--provider',
      'openai',
      '--parent-run-id',
      job.input.parentRunId,
      ...(job.input.mmvId ? ['--mmv-id', job.input.mmvId] : []),
      '--no-fipe',
      '--persist-findings',
    ],
    env,
    (line) => {
      lines.push(line);
      log(line);
    },
  );
  const runId = lines
    .find((line) => line.startsWith('Run: '))
    ?.match(/^Run:\s+([0-9a-f-]{36})$/iu)?.[1];
  if (code !== 0 || !runId) throw new Error('MODEL_YEAR_PARENT_REUSE_FAILED');
  return runId;
}
