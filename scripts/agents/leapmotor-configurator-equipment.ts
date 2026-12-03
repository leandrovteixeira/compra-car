/** Source-bound Brazilian OEM configurator reader, for the existing Spec Agent.
 * Deterministic and review-only: never infer a REEV from default BEV equipment.
 */
import {createHash} from 'node:crypto';
import {decodeOfficialHtmlEntities} from '@compra-car/adapter-openai';
export type ConfigEquipment27=Readonly<{ordinal:number;label:string;rawValue:'presente';kind:'binary';page:1;sourceExcerpt:string}>;
export type ConfigEquipmentResult27=Readonly<{url:string;hash:string;selectedVersion:'BEV'|'REEV';model:'B10'|'C10';items:readonly ConfigEquipment27[];yearExplicit:number|null}>;
const plain=(html:string)=>decodeOfficialHtmlEntities(html
 .replace(/<script\b[^>]*>[\s\S]*?<\/script>/giu,' ')
 .replace(/<style\b[^>]*>[\s\S]*?<\/style>/giu,' ')
 .replace(/<!--[\s\S]*?-->/gu,' ')
 .replace(/<[^>]*>/gu,' ')).replace(/\s+/gu,' ').trim();
const key=(s:string)=>s.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().replace(/[^a-z0-9]+/gu,' ').trim();
export function parseLeapmotorConfiguratorEquipment27(input:{
 url:string;html:string;expectedModel:'B10'|'C10';expectedVersion:'BEV'|'REEV';
}):ConfigEquipmentResult27{
 const {html,expectedModel,expectedVersion}=input;
 const u=new URL(input.url);
 if(u.protocol!=='https:'||u.hostname!=='www.leapmotor.com.br'||
  u.pathname!=='/'+expectedModel.toLowerCase()+'/monte.html'||
  (u.searchParams.has('mvs')&&!/^[A-Za-z0-9]{5,20}$/u.test(u.searchParams.get('mvs')??''))||
  (u.searchParams.has('year')&&!/^20[2-9]\d$/u.test(u.searchParams.get('year')??''))||
  html.length<500||html.length>2_000_000)throw Error('SPEC_CONFIG_SOURCE_INVALID');
 const text=plain(html);
 // The selector lists both trims. Only the active "Seu carro" section
 // proves which equipment list is selected; no inference from selector tiles.
 const modelKey=expectedModel.toLowerCase();
 const selected=/Seu carro\s+(.{3,100}?)\s+(?:Valor Total|Valor indisponível)/iu.exec(text)?.[1]??'';
 if(!key(selected).includes(modelKey))throw Error('SPEC_CONFIG_SELECTED_VERSION_MISSING');
 const normalized=key(selected);
 const variant:'BEV'|'REEV'|null=
  /(?:ultra hibrido|ultra hibrida|reev)/u.test(normalized)?'REEV':
  /(?:eletrico|eletrica|bev)/u.test(normalized)?'BEV':null;
 if(!variant||variant!==expectedVersion)throw Error('SPEC_CONFIG_SELECTED_VERSION_MISMATCH');
 // Read only <li> entries in the OEM "Itens de Série" section.
 const section=html.match(/<h[1-6]\b[^>]*>\s*Itens de S[eé]rie\s*<\/h[1-6]>([\s\S]{1,200000}?)(?=<h[1-6]\b[^>]*>[^<]*(?:CORES DISPON[IÍ]VEIS|Acess[oó]rios)|<\/section>)/iu)?.[1]??'';
 if(!section)throw Error('SPEC_CONFIG_ITEMS_SECTION_UNREADABLE');
 const entries=[...section.matchAll(/<li\b[^>]*>([\s\S]*?)<\/li>/giu)]
   .map(x=>plain(x[1]??''));
 const unique=new Map<string,string>();
 for(const x of entries){
  const label=x.trim(),k=key(label);
  if(label.length<5||label.length>280||!k||unique.has(k))continue;
  unique.set(k,label);
 }
 if(unique.size<12||unique.size>180)throw Error('SPEC_CONFIG_EQUIPMENT_COVERAGE_INVALID');
 return {url:u.toString(),hash:createHash('sha256').update(html).digest('hex'),
  selectedVersion:variant,model:expectedModel,
  items:[...unique.values()].map((label,i)=>({ordinal:i+1,label,
    rawValue:'presente' as const,kind:'binary' as const,page:1 as const,sourceExcerpt:label})),
  yearExplicit:u.searchParams.has('year')?Number(u.searchParams.get('year')):null};
}
export async function readLeapmotorConfiguratorEquipment27(input:{
 url:string;expectedModel:'B10'|'C10';expectedVersion:'BEV'|'REEV';
 fetcher?:typeof fetch;
}):Promise<ConfigEquipmentResult27>{
 const f=input.fetcher??fetch;
 const response=await f(input.url,{redirect:'follow',headers:{
  accept:'text/html','accept-language':'pt-BR,pt;q=0.9'
 },signal:AbortSignal.timeout(30000)});
 if(!response.ok||response.status!==200)throw Error('SPEC_CONFIG_FETCH_FAILED');
 if(!(response.headers.get('content-type')??'').includes('text/html'))
  throw Error('SPEC_CONFIG_HTML_REQUIRED');
 return parseLeapmotorConfiguratorEquipment27({...input,url:response.url,html:await response.text()});
}
