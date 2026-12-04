import { createServer, type IncomingMessage, type ServerResponse } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { jeepApproved, jeepSource, runBrowserWorker, type WorkerState } from './browser-worker';

const token = Buffer.from(process.env.BROWSER_WORKER_TOKEN ?? '');
const limits = {
  durationMs: integer('BROWSER_WORKER_DURATION_MS', 120000, 600000),
  stepMs: integer('BROWSER_WORKER_STEP_MS', 12000, 30000),
  requests: integer('BROWSER_WORKER_REQUESTS', 300, 1000),
  navigations: 1,
  maxEvidence: integer('BROWSER_WORKER_EVIDENCE', 1000, 5000),
  rssBytes: integer('BROWSER_WORKER_RSS_MB', 256, 2048) * 1024 * 1024,
};
const concurrency = integer('BROWSER_WORKER_CONCURRENCY', 1, 4);
const approved = jeepApproved(process.env.BROWSER_WORKER_JEEP_APPROVED === 'true');
interface Job {
  id: string;
  state: WorkerState;
  controller: AbortController;
  result?: Awaited<ReturnType<typeof runBrowserWorker>>;
}
const jobs = new Map<string, Job>();
let running = 0;
let draining = false;

function integer(name: string, fallback: number, maximum: number) {
  const raw = process.env[name];
  if (raw === undefined) return fallback;
  const value = Number(raw);
  if (!Number.isSafeInteger(value) || value < 1 || value > maximum)
    throw new Error('Invalid ' + name);
  return value;
}

function send(response: ServerResponse, status: number, value: unknown) {
  response.writeHead(status, { 'content-type': 'application/json', 'cache-control': 'no-store' });
  response.end(JSON.stringify(value));
}

function view(job: Job) {
  return job.result ?? { id: job.id, state: job.state };
}

function pump() {
  for (const job of jobs.values()) {
    if (running >= concurrency) break;
    if (job.state !== 'QUEUED') continue;
    running++;
    job.state = 'RUNNING';
    console.log(JSON.stringify({ id: job.id, state: job.state, sourceId: jeepSource.id }));
    void runBrowserWorker(jeepSource, {
      id: job.id,
      approved,
      deployment: 'hosted',
      signal: job.controller.signal,
      limits,
    })
      .then((result) => {
        job.result = result;
        job.state = result.state;
        const {
          id,
          state,
          reason,
          source,
          discovered,
          processed,
          issues,
          unprocessedSections,
          blockedStatuses,
          durationMs,
          requests,
          navigations,
          peakWorkerRss,
          estimatedAiCost,
        } = result;
        console.log(
          JSON.stringify({
            id,
            state,
            reason,
            source,
            discovered,
            processed,
            issues,
            unprocessedSections,
            blockedStatuses,
            durationMs,
            requests,
            navigations,
            peakWorkerRss,
            estimatedAiCost,
          }),
        );
      })
      .catch(() => {
        job.state = 'FAILED';
        console.log(
          JSON.stringify({ id: job.id, state: job.state, reason: 'RESULT_ASSEMBLY_FAILED' }),
        );
      })
      .finally(() => {
        running--;
        pump();
      });
  }
}

async function readRequest(request: IncomingMessage): Promise<unknown> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const bytes = Buffer.from(chunk);
    size += bytes.length;
    if (size > 4096) throw new Error('BODY_LIMIT');
    chunks.push(bytes);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8')) as unknown;
}

async function handle(request: IncomingMessage, response: ServerResponse) {
  if (request.method === 'GET' && request.url === '/healthz') {
    return send(response, draining ? 503 : 200, { status: draining ? 'draining' : 'ready' });
  }
  const auth = Buffer.from(request.headers.authorization ?? '');
  const expected = Buffer.concat([Buffer.from('Bearer '), token]);
  if (auth.length !== expected.length || !timingSafeEqual(auth, expected))
    return send(response, 401, { error: 'UNAUTHORIZED' });
  if (request.method === 'POST' && request.url === '/runs') {
    if (draining) return send(response, 503, { error: 'DRAINING' });
    const body = (await readRequest(request).catch(() => null)) as {
      id?: unknown;
      sourceId?: unknown;
    } | null;
    if (
      typeof body?.id !== 'string' ||
      !/^[a-zA-Z0-9_-]{1,64}$/.test(body.id) ||
      body.sourceId !== jeepSource.id
    ) {
      return send(response, 400, { error: 'INVALID_REQUEST' });
    }
    const existing = jobs.get(body.id);
    if (existing) return send(response, 200, view(existing));
    if (jobs.size >= 100) {
      const terminal = [...jobs].find(
        ([, job]) => job.state !== 'QUEUED' && job.state !== 'RUNNING',
      );
      if (!terminal) return send(response, 429, { error: 'QUEUE_FULL' });
      jobs.delete(terminal[0]);
    }
    const job: Job = { id: body.id, state: 'QUEUED', controller: new AbortController() };
    jobs.set(job.id, job);
    send(response, 202, view(job));
    setImmediate(pump);
    return;
  }
  const match = /^\/runs\/([a-zA-Z0-9_-]{1,64})$/.exec(request.url ?? '');
  const job = match ? jobs.get(match[1]!) : undefined;
  if (!job) return send(response, 404, { error: 'RUN_NOT_FOUND' });
  if (request.method === 'GET') return send(response, 200, view(job));
  if (request.method === 'DELETE') {
    if (job.state === 'QUEUED') job.state = 'CANCELLED';
    if (job.state === 'RUNNING') job.controller.abort();
    return send(response, 202, view(job));
  }
  return send(response, 405, { error: 'METHOD_NOT_ALLOWED' });
}

if (token.length < 32) throw new Error('BROWSER_WORKER_TOKEN must contain at least 32 bytes');
const server = createServer(
  { headersTimeout: 5000, requestTimeout: 10000, keepAliveTimeout: 3000 },
  (request, response) => {
    void handle(request, response).catch(() => {
      if (!response.headersSent) send(response, 500, { error: 'INTERNAL_ERROR' });
    });
  },
);
server.listen(integer('PORT', 8080, 65535), process.env.BROWSER_WORKER_HOST ?? '127.0.0.1');
for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.once(signal, () => {
    draining = true;
    for (const job of jobs.values()) {
      if (job.state === 'QUEUED') job.state = 'CANCELLED';
      job.controller.abort();
    }
    server.close();
  });
}
