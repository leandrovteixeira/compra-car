/**
 * QA-only OpenAI organization finance collector.
 *
 * Requires OPENAI_ADMIN_KEY, SUPABASE_SERVER_KEY and staging Supabase URL.
 * Never stores secret keys and never settles an individual job.
 * Usage is per minute; provider costs are daily and may be revised.
 *
 * Usage:
 *   OPENAI_ADMIN_KEY=... SUPABASE_URL=... SUPABASE_SERVER_KEY=... \
 *   pnpm exec tsx scripts/agents/collect-openai-agent-costs.ts 2026-12-08
 *
 * Fetches UTC day's minute completions and daily cost, grouped by API key.
 */
import { createLegacySupabaseClient } from '@compra-car/adapter-supabase';

export type ProviderResult = Record<string, unknown>;
type ProviderBucket = {start_time: number;end_time:number;results: ProviderResult[]};
type ProviderPage = {data: ProviderBucket[];has_more?:boolean;next_page?:string|null};
type Fetcher = typeof fetch;

const stagingUrl = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
function finiteCount(value: unknown): number {
  const n=Number(value ?? 0);
  if(!Number.isSafeInteger(n)||n<0) throw new Error('OPENAI_USAGE_INVALID_COUNT');
  return n;
}
function identity(value:unknown):string {
  return typeof value==='string' ? value.trim() : '';
}
function unix(s:string):number {
  const n=Date.parse(s+'T00:00:00Z');
  if(!/^\d{4}-\d{2}-\d{2}$/.test(s)||!Number.isFinite(n)||new Date(n).toISOString().slice(0,10)!==s)
    throw new Error('OPENAI_COLLECT_INVALID_DATE');
  return Math.floor(n/1000);
}
function utc(ts:number):string{return new Date(ts*1000).toISOString();}
export async function fetchOrganizationBuckets(
  fetcher:Fetcher,adminKey:string,endpoint:'usage/completions'|'costs',
  start:number,end:number,
):Promise<ProviderBucket[]>{
  const output:ProviderBucket[]=[];
  let page:string|null=null;
  const seen=new Set<string>();
  for(let request=0;request<100;request++){
    const url=new URL('https://api.openai.com/v1/organization/'+endpoint);
    url.searchParams.set('start_time',String(start));
    url.searchParams.set('end_time',String(end));
    url.searchParams.set('bucket_width',endpoint==='costs'?'1d':'1m');
    url.searchParams.append('group_by','api_key_id');
    url.searchParams.append('group_by','project_id');
    if(endpoint==='usage/completions')url.searchParams.append('group_by','model');
    url.searchParams.set('limit',endpoint==='costs'?'7':'1440');
    if(page)url.searchParams.set('page',page);
    let response:Response|undefined;
    for(let attempt=0;attempt<3;attempt++){
      try{
        response=await fetcher(url,{headers:{Authorization:'Bearer '+adminKey},signal:AbortSignal.timeout(15000)});
      }catch{
        response=undefined;
        if(attempt===2)throw new Error('OPENAI_ORG_USAGE_UNREACHABLE');
      }
      if(response&&(response.ok||(response.status!==429&&response.status<500)))break;
      if(attempt<2)await new Promise(resolve=>setTimeout(resolve,250*2**attempt));
    }
    if(!response)throw new Error('OPENAI_ORG_USAGE_UNREACHABLE');
    if(!response.ok)throw new Error('OPENAI_ORG_USAGE_HTTP_'+response.status);
    const result=await response.json() as ProviderPage;
    if(!Array.isArray(result.data))throw new Error('OPENAI_ORG_USAGE_BAD_RESPONSE');
    output.push(...result.data);
    if(!result.has_more) return output;
    if(!result.next_page||seen.has(result.next_page))
      throw new Error('OPENAI_ORG_USAGE_INVALID_PAGINATION');
    seen.add(result.next_page);
    page=result.next_page;
  }
  throw new Error('OPENAI_ORG_USAGE_PAGINATION_LIMIT');
}
export function minuteRows(buckets:ProviderBucket[]){
  const rows:Array<Record<string,unknown>>=[];
  for(const bucket of buckets)for(const x of bucket.results){
    if(bucket.end_time-bucket.start_time!==60)throw new Error('OPENAI_USAGE_WRONG_BUCKET');
    rows.push({
      api_key_id:identity(x.api_key_id),project_id:identity(x.project_id),
      model:identity(x.model),minute_start:utc(bucket.start_time),
      minute_end:utc(bucket.end_time),
      requests:finiteCount(x.num_model_requests),
      input_tokens:finiteCount(x.input_tokens),
      output_tokens:finiteCount(x.output_tokens),
      cached_input_tokens:finiteCount(x.input_cached_tokens),
      provider_collected_at:new Date().toISOString(),
    });
  }
  return rows;
}
export function costRows(buckets:ProviderBucket[]){
  const totals=new Map<string,{api_key_id:string;project_id:string;cost_date:string;currency:string;confirmed_usd:number}>();
  for(const bucket of buckets)for(const x of bucket.results){
    if(bucket.end_time-bucket.start_time!==86400)throw new Error('OPENAI_COST_WRONG_BUCKET');
    const amount=x.amount as {currency?:unknown;value?:unknown}|undefined;
    if(!amount||amount.currency!=='usd')throw new Error('OPENAI_COST_NOT_USD');
    const cost=Number(amount.value);
    if(!Number.isFinite(cost)||cost<0)throw new Error('OPENAI_COST_INVALID_AMOUNT');
    const key=identity(x.api_key_id),project=identity(x.project_id);
    const date=utc(bucket.start_time).slice(0,10);
    const id=JSON.stringify([key,project,date]);
    const previous=totals.get(id);
    totals.set(id,{api_key_id:key,project_id:project,cost_date:date,
      currency:'usd',confirmed_usd:(previous?.confirmed_usd ?? 0)+cost});
  }
  return [...totals.values()].map(row=>({...row,provider_collected_at:new Date().toISOString()}));
}
export async function collectOpenaiAgentCosts(date:string,fetcher:Fetcher=fetch){
  if(process.env.APP_ENV!=='qa'||process.env.SUPABASE_URL!==stagingUrl)
    throw new Error('OPENAI_FINANCE_QA_ONLY');
  const admin=process.env.OPENAI_ADMIN_KEY?.trim();
  const serverKey=process.env.SUPABASE_SERVER_KEY?.trim();
  if(!admin||!serverKey)throw new Error('OPENAI_FINANCE_CREDENTIALS_REQUIRED');
  const start=unix(date),end=start+86400;
  // Avoid ingesting an incomplete calendar day as a finalized financial record;
  // re-collection of older days handles provider billing corrections.
  if(end>Math.floor(Date.now()/1000))throw new Error('OPENAI_COST_DATE_NOT_CLOSED');
  const client=createLegacySupabaseClient({url:stagingUrl,serverKey});
  const [usage,costs]=await Promise.all([
    fetchOrganizationBuckets(fetcher,admin,'usage/completions',start,end),
    fetchOrganizationBuckets(fetcher,admin,'costs',start,end),
  ]);
  const minute=minuteRows(usage), daily=costRows(costs);
  for(let i=0;i<minute.length;i+=250){
    const {error}=await client.from('qa_openai_usage_minute')
      .upsert(minute.slice(i,i+250),{onConflict:'api_key_id,project_id,model,minute_start'});
    if(error)throw new Error('OPENAI_USAGE_UPSERT_FAILED: '+error.message);
  }
  for(let i=0;i<daily.length;i+=250){
    const {error}=await client.from('qa_openai_cost_daily')
      .upsert(daily.slice(i,i+250),{onConflict:'api_key_id,project_id,cost_date'});
    if(error)throw new Error('OPENAI_COST_UPSERT_FAILED: '+error.message);
  }
  return {date,minuteRows:minute.length,costRows:daily.length,
    note:'No job-level billed amount was inferred or settled.'};
}
if(process.argv[1]?.endsWith('collect-openai-agent-costs.ts')){
  const date=process.argv[2];
  collectOpenaiAgentCosts(date).then(x=>console.log(JSON.stringify(x)))
    .catch(e=>{console.error(e instanceof Error?e.message:'OPENAI_FINANCE_ERROR');process.exitCode=1;});
}
