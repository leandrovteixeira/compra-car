import { AsyncLocalStorage } from 'node:async_hooks';
import { createHash } from 'node:crypto';
import OpenAI from 'openai';

type Scope = Readonly<{ agent: string; jobId?: string; target?: string }>;
const scopes = new AsyncLocalStorage<Scope>();

export function withOpenAiScope<T>(scope: Scope, work: () => T): T {
  return scopes.run(scope, work);
}

export function guardedOpenAiFetch(agent: string, send: typeof fetch = fetch,
  env: NodeJS.ProcessEnv = process.env): typeof fetch {
  return async (input, init) => {
    const project = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
    const configured = env.SUPABASE_URL ?? env.NEXT_PUBLIC_SUPABASE_URL;
    if (env.APP_ENV === 'production' && configured && configured.replace(/\/$/u,'') !== project)
      return send(input, init);
    const key = env.SUPABASE_SERVER_KEY ?? env.SUPABASE_SERVICE_ROLE_KEY;
    if (env.APP_ENV !== 'qa' || configured?.replace(/\/$/u,'') !== project || !key?.trim())
      throw Error('GLOBAL_AI_GATE_UNAVAILABLE');
    const scope = scopes.getStore();
    const url = new URL(input instanceof Request ? input.url : String(input));
    // Counting cannot generate a response. It still requires a permitted
    // compact job in QA, ahead of financial admission.
    const countOnly = url.pathname === '/v1/responses/input_tokens';
    const body = typeof init?.body === 'string' ? init.body
      : input instanceof Request && !init?.body ? await input.clone().text() : null;
    const hash = (url.pathname === '/v1/responses' || countOnly) && body
      ? createHash('sha256').update(body).digest('hex') : null;
    let decision: unknown;
    try {
      const response = await send(project+'/rest/v1/rpc/qa_s28_gate_openai_send',{
        method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},
        body:JSON.stringify({p_agent:scope?.agent??agent,p_job:scope?.jobId??null,
          p_scope:scope?.target??agent,p_hash:hash,p_count:countOnly}),
        signal:AbortSignal.timeout(5000),
      });
      if (!response.ok) throw Error('POLICY_READ_FAILED');
      decision=await response.json();
    } catch {
      throw Error('GLOBAL_AI_GATE_UNAVAILABLE');
    }
    if (decision!=='ALLOWED') throw Error('GLOBAL_AI_GATE_DENIED');
    return send(input,init);
  };
}

export function createGatedOpenAi(agent: string, options: NonNullable<ConstructorParameters<typeof OpenAI>[0]>) {
  return new OpenAI({...options,fetch:guardedOpenAiFetch(agent,options.fetch as typeof fetch|undefined)});
}
