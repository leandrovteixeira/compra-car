import { isVolkswagenPilotVariant, compatibleVolkswagenLabel, matchesFipeBrand } from './s28f-brand';
import { fipeSearchModelMatches, fipeGenericElectricCandidate } from '@compra-car/core/agents';
import {
  createLegacySupabaseClient, readUnmappedFipeTargets, readFipeYearMonitor,
  recordFipeValuations, type FipeYearMonitor,
} from '@compra-car/adapter-supabase';

type FipeItem={code:string;name:string};
type Mmv={id:string;brand:string;model:string;official_version_label:string|null;powertrain_label:string|null};
type CallBudget={count:number;max:number;retried?:boolean};
const BASE='https://fipe.parallelum.com.br/api/v2';
const normalize=(s:string)=>s.normalize('NFKD').replace(/[\u0300-\u036f]/g,'')
  .toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
const modelTokens=(s:string)=>normalize(s).split(' ').filter(Boolean);
// Published FIPE Ranger descriptions use Chassi/Mec./Aut. for CH/MT/AT.
// Preserve transmission as a required discriminator, including partial candidates.
const fipeVersionTokens=(s:string)=>modelTokens(s).map(token=>
  token==='ch'?'chassi':['mec','manual'].includes(token)?'mt':
  ['aut','automatico','automatica'].includes(token)?'at':token);

function splitCommercialModelYear(version: string) {
  const match = /\s+(19\d{2}|20\d{2}|2100)$/u.exec(version.trim());
  return match
    ? { version: version.trim().slice(0, match.index), modelYear: Number(match[1]) }
    : { version, modelYear: null };
}

export function fipeDatedVersionMatches(input: {
  model: string;
  version: string;
  label: string;
  fuel: string;
  modelYear: number;
}): boolean {
  const commercial = splitCommercialModelYear(input.version);
  if (commercial.modelYear !== input.modelYear || !matchingModel(input, input.label)) {
    return false;
  }

  const required = fipeVersionTokens(commercial.version);
  const source = fipeVersionTokens(input.label+' '+input.fuel);
  const fuel = modelTokens(input.fuel);
  if (
    ['flex', 'diesel', 'gasolina'].some(
      (token) => required.includes(token) && !fuel.includes(token),
    )
  ) {
    return false;
  }
  if (!required.every((token) => source.includes(token))) return false;

  // Only omit known mechanical descriptors. Additional trim and electrification
  // terms still distinguish versions such as Longitude and Longitude Night Eagle.
  const descriptiveLabel = input.label.replace(/\b\d[.,]\d{1,2}\b/gu, '');
  const known = new Set([...modelTokens(input.model), ...required]);
  return fipeVersionTokens(descriptiveLabel).every(
    (token) =>
      known.has(token) ||
      /^(?:t\d{2,4}|[24]x[24]|\d{1,2}v|v[468]|tb|turbo|aut|at|mt|cvt|flex|diesel|gasolina)$/u.test(token),
  );
}

function matchingModel(mmv:Pick<Mmv,'model'>,label:string):boolean {
 return fipeSearchModelMatches(mmv.model,label);
}
/** Ranking is only a request-budget priority, never a canonical approval.
 * Prefer exact commercial version evidence before scanning historical FIPE rows.
 */
export function fipeModelPriority(input:{model:string;version:string|null},label:string):number{
 if(!matchingModel({model:input.model},label))return -1;
 const source=modelTokens(label);
 const version=modelTokens(splitCommercialModelYear(input.version??'').version);
 const overlap=version.filter(token=>source.includes(token)).length;
 const numeric=version.filter(token=>/^\\d+$/u.test(token)||/^v\\d+$/u.test(token));
 const missingPowertrain=numeric.filter(token=>!source.includes(token)).length;
 return overlap*3-missingPowertrain*10;
}
/** Exact token membership is order-independent; a FIPE string may reorder
 * trim/engine/traction. Missing key engine facts never become a strong match.
 */
/** The FIPE may name a range-extender by its combustion engine instead of REEV.
 * This is a candidate signal only, never an automatic FIPE confirmation.
 * Require exact base model, published hybrid fuel and an observed MY.
 */
export function fipeRangeExtenderDescriptorMatch(input:{
 targetModel:string;commercialPowertrain:string|null;
 fipeLabel:string;fipeFuel:string;fipeModelYear:number;
 validatedModelYears:readonly number[];
}):boolean{
 const target=normalize(input.targetModel),label=normalize(input.fipeLabel);
 const fuel=normalize(input.fipeFuel);
 if(!/\breev\b/u.test(normalize(input.commercialPowertrain??'')) ||
   !fuel.includes('hibrid') ||
   !input.validatedModelYears.includes(input.fipeModelYear) ||
   !/^\d{4}$/u.test(String(input.fipeModelYear)) ||
   !label.startsWith(target+' '))return false;
 // Example: "B10 1.5 16V" -> "b10 1 5 16v" (normalized).
 return /^\d+\s+\d+\s+\d+v$/u.test(label.slice(target.length).trim());
}
/** Exact FIPE descriptor checks are separate from commercial labels. */
export function fipeVersionEvidence(version:string,label:string,fuel=''):{
  strong:boolean;partial:boolean
}{
 const target=fipeVersionTokens(splitCommercialModelYear(version).version),source=fipeVersionTokens(label+' '+fuel);
 const transmissionMatches=['mt','at'].every(t=>!target.includes(t)||
   (source.includes(t)&&!source.includes(t==='mt'?'at':'mt')));
 const descriptorMatches=['chassi','diesel','flex','gasolina'].every(t=>
   !target.includes(t)||source.includes(t));
 const trim=target.filter(x=>/^[a-z]{2,5}$/u.test(x)&&
   !['diesel','flex','turbo','at','mt'].includes(x));
 const engine=target.filter(x=>/^\d+$/u.test(x)||/^v\d+$/u.test(x));
 const engineMatches=engine.every(x=>source.includes(x));
 const trimMatches=trim.every(x=>source.includes(x));
 return {strong:descriptorMatches&&transmissionMatches&&engineMatches&&trimMatches&&target.every(x=>source.includes(x)),
  partial:descriptorMatches&&transmissionMatches&&engineMatches&&trimMatches};
}
class FipeReadError extends Error {
  constructor(code: string, readonly retryable = false, readonly retryAfterMs?: number) {
    super(code);
  }
}

const transientHttp = new Set([502, 503, 504]);
const transientNetwork = new Set(['ECONNRESET', 'ETIMEDOUT', 'EAI_AGAIN', 'UND_ERR_CONNECT_TIMEOUT']);

export function fipeRetryAfter(value: string | null, now = Date.now()): number {
  const delay = value && /^\d+$/u.test(value.trim())
    ? Number(value) * 1000
    : value ? Date.parse(value) - now : NaN;
  return Number.isFinite(delay) ? Math.min(86400000, Math.max(60000, delay)) : 3600000;
}

async function readOnce(path: string, transport: typeof fetch) {
  const signal = AbortSignal.timeout(15000);
  let response: Response;
  try {
    response = await transport(BASE + path, { headers: { Accept: 'application/json' }, signal });
  } catch (error) {
    if (signal.aborted || (error instanceof Error && error.name === 'TimeoutError'))
      throw new FipeReadError('FIPE_REQUEST_TIMEOUT', true);
    const cause = error instanceof Error ? (error.cause as { code?: string } | undefined) : undefined;
    if (cause?.code && transientNetwork.has(cause.code))
      throw new FipeReadError('FIPE_NETWORK_TRANSIENT', true);
    throw new FipeReadError('FIPE_NETWORK_ERROR');
  }
  if (!response.ok) {
    await response.body?.cancel().catch(() => {});
    throw new FipeReadError(
      response.status === 429 ? 'FIPE_RATE_LIMITED' : 'FIPE_HTTP_' + response.status,
      transientHttp.has(response.status),
      response.status === 429 ? fipeRetryAfter(response.headers.get('retry-after')) : undefined,
    );
  }
  try {
    return await response.json() as unknown;
  } catch (error) {
    if (signal.aborted) throw new FipeReadError('FIPE_REQUEST_TIMEOUT', true);
    if (error instanceof SyntaxError) throw new FipeReadError('FIPE_RESPONSE_INVALID_JSON');
    throw new FipeReadError('FIPE_RESPONSE_READ_FAILED');
  }
}

export async function readFipeJson(
  path: string, budget: CallBudget, transport: typeof fetch = fetch,
  wait: (ms: number) => Promise<unknown> = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  log: (message: string) => void = () => {},
): Promise<unknown> {
  const stage = path.endsWith('/brands') ? 'brands' : path.endsWith('/models') ? 'models'
    : path.endsWith('/years') ? 'years' : 'valuation';
  for (;;) {
    if (budget.count >= budget.max) throw new FipeReadError('FIPE_REQUEST_BUDGET_EXHAUSTED');
    budget.count++;
    try {
      return await readOnce(path, transport);
    } catch (error) {
      if (!(error instanceof FipeReadError)) throw error;
      const retry = error.retryable && !budget.retried && budget.count < budget.max;
      log(`FIPE transport: stage=${stage} code=${error.message} requests=${budget.count} retry=${retry}`);
      if (!retry) throw error;
      budget.retried = true;
      await wait(750);
    }
  }
}
function items(x:unknown):FipeItem[]{
 if(!Array.isArray(x))throw new Error('FIPE_RESPONSE_UNEXPECTED');
 return x.filter((v):v is FipeItem=>v!==null&&typeof v==='object'&&
 typeof v.code==='string'&&typeof v.name==='string');
}
function month(ref:string):{year:number;month:number}|null{
 const match=ref.match(/(?:^|\D)(20\d{2})[-/](0?[1-9]|1[0-2])(?:$|\D)/);
 if(match)return {year:Number(match[1]),month:Number(match[2])};
 const pt=/^(janeiro|fevereiro|março|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro) de (20\d{2})$/i.exec(ref.trim());
 if(!pt)return null;
 return {year:Number(pt[2]),month:1+['janeiro','fevereiro','março','abril','maio','junho','julho','agosto','setembro','outubro','novembro','dezembro'].indexOf(pt[1]!.toLowerCase())};
}
function price(text:string):number|null{
 const n=Number(text.replace(/[^\d,.]/g,'').replace(/\./g,'').replace(',','.'));
 return Number.isFinite(n)&&n>0?n:null;
}
export async function monitorFipeYears(
  target: FipeYearMonitor,
  getJson: (path: string) => Promise<unknown>,
  budget: CallBudget,
) {
  if (!/^\/cars\/(?:brands\/\d+\/models\/\d+|\d{6}-\d)\/years$/.test(target.path) ||
      !Number.isInteger(target.latest) || target.latest < 2001 || target.latest > 2100)
    throw new Error('FIPE_MONITOR_TARGET_INVALID');
  const years = items(await getJson(target.path));
  const codes = new Set(years.map(y => y.code).filter(code =>
    /^20\d{2}-\d+$/.test(code) && Number(code.slice(0, 4)) > target.latest));
  const rows = [];
  for (const code of [...codes].sort().reverse()) {
    if (budget.count >= budget.max) throw new Error('FIPE_REQUEST_BUDGET_EXHAUSTED');
    const path = target.path + '/' + code;
    const detail = await getJson(path) as Record<string, unknown>;
    const year = Number(code.slice(0, 4));
    const reference = month(String(detail.referenceMonth ?? ''));
    const amount = price(String(detail.price ?? ''));
    const exact = (s: unknown) => String(s ?? '').trim().replace(/\s+/g, ' ').toUpperCase();
    if (detail.codeFipe !== target.code || exact(detail.model) !== exact(target.label) ||
        exact(detail.brand) !== exact(target.brand) || Number(detail.modelYear) !== year ||
        !reference || year > reference.year + 1 || !amount) continue;
    rows.push({
      fipe_code: target.code, model_year: year, fuel_code: String(detail.fuelAcronym ?? ''),
      reference_year: reference.year, reference_month: reference.month, valuation_brl: amount,
      manufacturer_label: detail.brand, fipe_model_label: detail.model,
      source_provider: 'parallelum-v2', source_url: BASE + path, raw_payload: detail,
    });
  }
  return rows;
}

export async function runFipePilot(
 env:NodeJS.ProcessEnv=process.env,
 log:(message:string)=>void=console.log,
 scope:{brand?:string;mmvId?:string;fipeCode?:string;originalCode?:string}={},
){
 if(env.APP_ENV!=='qa'||env.SUPABASE_URL!=='https://shfsjyjxmgwnlexmdkcs.supabase.co')
  throw new Error('FIPE_QA_ONLY');
 if(!env.SUPABASE_SERVER_KEY)throw new Error('FIPE_SUPABASE_KEY_REQUIRED');
 const db=createLegacySupabaseClient({url:env.SUPABASE_URL,serverKey:env.SUPABASE_SERVER_KEY});
 const max=Math.min(40,Math.max(1,Number(env.FIPE_PILOT_MAX_REQUESTS||'25')));
 const budget:CallBudget={count:0,max};
 const getJson=(path:string)=>readFipeJson(path,budget,fetch,undefined,log);
 if (scope.mmvId && scope.brand) {
   const monitor = await readFipeYearMonitor(db, scope.mmvId);
   if (monitor) {
     if (normalize(scope.brand) !== normalize(monitor.brand)) throw new Error('FIPE_BRAND_SCOPE_REQUIRED');
     const observations = await monitorFipeYears(monitor, getJson, budget);
     await recordFipeValuations(db, observations);
     return { requests: budget.count, requestRetries: budget.retried ? 1 : 0,
       candidateCount: 0, valuationCount: observations.length, targets: 1 };
   }
 }
 const {data:mmvs,error:mmvError}=await readUnmappedFipeTargets(db,scope.mmvId);
 if(mmvError)throw new Error('FIPE_UNMAPPED_MMVS_UNAVAILABLE');
 const scopedIds=(mmvs||[]).filter(x=>
   (!scope.brand||normalize(x.brand)===normalize(scope.brand))&&
   (!scope.mmvId||x.mmv_id===scope.mmvId)).map(x=>x.mmv_id);
 const {data:mmvPowertrains,error:powertrainError}=scopedIds.length?
  await db.from('catalog_mmvs').select('id,powertrain_label').in('id',scopedIds):
  {data:[],error:null};
 if(powertrainError)throw new Error('FIPE_MMV_POWERTRAIN_UNAVAILABLE');
 const powertrainById=new Map((mmvPowertrains??[]).map(x=>[x.id,x.powertrain_label]));
 const targets=(mmvs||[]).filter(x=>
   (!scope.brand || normalize(x.brand)===normalize(scope.brand)) &&
   (!scope.mmvId || x.mmv_id===scope.mmvId)
 ).map(x=>({
   id:x.mmv_id,brand:x.brand,model:x.model,official_version_label:x.official_version_label,powertrain_label:powertrainById.get(x.mmv_id)??null,
 })) as Mmv[];
 if(!targets.length){
   log(JSON.stringify({requests:0,requestLimit:max,targets:0,
     candidatesObserved:0,valuationsObserved:0}));
   return {requests:0,requestRetries:0,candidateCount:0,valuationCount:0,targets:0};
 }
 const requestedBrand=normalize(scope.brand??targets[0]!.brand);
 if(targets.some(t=>normalize(t.brand)!==requestedBrand))throw new Error('FIPE_BRAND_SCOPE_REQUIRED');
 const brands=items(await getJson('/cars/brands'));
 const matches=brands.filter(x=>{
   const provider=normalize(x.name),request=requestedBrand;
   return matchesFipeBrand(request,provider);
 });
 if(matches.length!==1)throw new Error('FIPE_MANUFACTURER_NOT_UNIQUELY_RESOLVED');
 const {data:approvedYears,error:yearsError}=await db.from('catalog_mmv_model_years')
  .select('mmv_id,model_year').in('mmv_id',targets.map(t=>t.id))
  .eq('status','ACTIVE');
 if(yearsError)throw new Error('FIPE_MMV_YEARS_UNAVAILABLE');
 const manufacturer=matches[0]!;
 const brandPath='/cars/brands/'+encodeURIComponent(manufacturer.code);
 const models=items(await getJson(brandPath+'/models'));
 let candidateCount=0,valuationCount=0;
 const rankedModels=[...models].sort((a,b)=>
   Math.max(...targets.map(t=>fipeModelPriority({model:t.model,version:t.official_version_label},b.name)))-
   Math.max(...targets.map(t=>fipeModelPriority({model:t.model,version:t.official_version_label},a.name))));
 for(const model of rankedModels){
   const relevant=targets.filter(t=>matchingModel(t,model.name));
   if(!relevant.length)continue;
   if(budget.count>=budget.max-2)break;
   const years=items(await getJson('/cars/brands/'+manufacturer.code+'/models/'+encodeURIComponent(model.code)+'/years'));
   // Newest FIPE model years first; avoid spending the complete daily cap
   // on historical data from 1998-2001 before reaching current MYs.
   // FIPE yearCode 32000 means zero-km, not model year 32000.
   // Keep it outside MY discovery and process documented MY years first.
   years.sort((a,b)=>{
     const year=(x:string)=>{
       const n=Number.parseInt(x.slice(0,4),10);
       return Number.isInteger(n)&&n>=1900&&n<=2100?n:0;
     };
     return year(b.code)-year(a.code);
   });
   for(const year of years){
     if(budget.count>=budget.max)break;
     // Preserve the provider's distinct year/fuel identifier exactly.
     const detail=await getJson('/cars/brands/'+manufacturer.code+'/models/'+encodeURIComponent(model.code)+'/years/'+encodeURIComponent(year.code)) as Record<string,unknown>;
     const fipeCode=typeof detail.codeFipe==='string'?detail.codeFipe:'';
     const label=typeof detail.model==='string'?detail.model:model.name;
     if(!/^\d{6}-\d$/.test(fipeCode))continue;
     const targetYear=Number(typeof detail.modelYear==='string'?detail.modelYear.match(/\d{4,5}/)?.[0]:detail.modelYear);
     // 32000 = FIPE zero-km sentinel, never a canonical MY.
     if(!Number.isInteger(targetYear)||targetYear<1900||targetYear>2100)continue;
     const reference=typeof detail.referenceMonth==='string'?month(detail.referenceMonth):null;
     const amount=typeof detail.price==='string'?price(detail.price):null;
     // Matching is review-only: do not promote a tentative FIPE code to canonical.
     for(const target of relevant) {
       if (['volkswagen','vw'].includes(normalize(target.brand)) &&
           isVolkswagenPilotVariant(target.model,target.official_version_label??'') &&
           !compatibleVolkswagenLabel(target.model,target.official_version_label??'',target.powertrain_label??'',label)) continue;
       const labelNorm=normalize(label), versionNorm=normalize(target.official_version_label||'');
       const h6Phev19=normalize(target.model)==='haval h6' &&
         versionNorm==='phev19' && /\\bh6 19\\b/.test(labelNorm);
       const evidence=fipeVersionEvidence(target.official_version_label||'',label,String(detail.fuel??''));
       const commercial = splitCommercialModelYear(target.official_version_label ?? '');
       const datedMatch = fipeDatedVersionMatches({
         model: target.model,
         version: target.official_version_label ?? '',
         label,
         fuel: String(detail.fuel ?? ''),
         modelYear: targetYear,
       });
       const extender=fipeRangeExtenderDescriptorMatch({
         targetModel:target.model,commercialPowertrain:target.powertrain_label,
         fipeLabel:label,fipeFuel:String(detail.fuel??''),
         fipeModelYear:targetYear,
         validatedModelYears:(approvedYears??[]).filter(y=>y.mmv_id===target.id)
           .map(y=>Number(y.model_year))
       });
       const genericElectric=fipeGenericElectricCandidate({model:target.model,
         version:commercial.version,powertrain:target.powertrain_label,label,
         fuel:String(detail.fuel??''),modelYear:targetYear,
         validatedModelYears:(approvedYears??[]).filter(y=>y.mmv_id===target.id).map(y=>Number(y.model_year))});
       if (commercial.modelYear !== null) {
         if (commercial.modelYear !== targetYear || (!datedMatch && !extender && !genericElectric)) continue;
       } else if (versionNorm && !evidence.partial && !h6Phev19 && !extender && !genericElectric) continue;
       const {error:candidateError}=await db.from('agent_fipe_mapping_candidates').upsert({
         mmv_id:target.id,fipe_code:fipeCode,fipe_model_label:label,provider:'parallelum-v2',
         source_url:BASE+'/cars/brands/'+manufacturer.code+'/models/'+model.code+'/years/'+year.code,
         match_confidence:evidence.strong||datedMatch?0.78:extender?0.76:0.55,
         evidence:{brandName:manufacturer.name,modelCode:model.code,modelLabel:model.name,yearCode:year.code,modelYear:targetYear,fuel:detail.fuel,
           commercialVersion:target.official_version_label,reviewRequired:true,
           reasonCode:genericElectric?'FIPE_GENERIC_ELECTRIC_MODEL_REQUIRES_REVIEW':datedMatch?'FIPE_DATED_VERSION_EQUIVALENCE':extender?'FIPE_REEV_ICE_DESCRIPTOR':null},
       },{onConflict:'mmv_id,fipe_code,provider',ignoreDuplicates:true});
       if(candidateError)throw new Error('FIPE_CANDIDATE_PERSIST_FAILED');
       candidateCount++;
     }
     if(reference&&amount&&Number.isInteger(targetYear)&&targetYear>=1900) {
       const {error:historyError}=await db.from('agent_fipe_valuation_history').upsert({
         fipe_code:fipeCode,model_year:targetYear,
         fuel_code:String(detail.fuelAcronym||''),reference_year:reference.year,
         reference_month:reference.month,valuation_brl:amount,
         manufacturer_label:String(detail.brand||manufacturer.name),
         fipe_model_label:label,source_provider:'parallelum-v2',
         source_url:BASE+'/cars/brands/'+manufacturer.code+'/models/'+model.code+'/years/'+year.code,
         raw_payload:detail,
       },{onConflict:'fipe_code,model_year,fuel_code,reference_year,reference_month,source_provider',ignoreDuplicates:true});
       if(historyError)throw new Error('FIPE_VALUATION_PERSIST_FAILED');
       valuationCount++;
     }
   }
 }
 log(JSON.stringify({requests:budget.count,requestLimit:budget.max,targets:targets.length,
   candidatesObserved:candidateCount,valuationsObserved:valuationCount}));
 return {requests:budget.count,requestRetries:budget.retried?1:0,candidateCount,valuationCount,targets:targets.length};
}
if(process.argv[1]?.endsWith('fipe-agent-pilot.ts')){
 runFipePilot().catch(e=>{console.error(e instanceof Error?e.message:'FIPE_UNKNOWN_ERROR');process.exitCode=1;});
}
