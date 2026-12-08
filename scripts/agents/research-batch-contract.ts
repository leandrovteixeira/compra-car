/** CC Research Batch v1. One TXT/JSON for all logical research roles.
 * Completely read-only: imported observations always require QA review.
 */
import {createHash} from 'node:crypto';

export const RESEARCH_ROLES=[
 'WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY',
 'MODEL_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE',
] as const;
export type ResearchRole=typeof RESEARCH_ROLES[number];
export type ResearchCandidate={
 agent:ResearchRole;finding_type:string;field:string;raw_value:string;
 unit:string|null;source_url:string;source_excerpt:string;notes:string;
};
export type ResearchSource={
 url:string;source_type:string;scope:string;source_excerpt:string;
};
export type ResearchDraft={
 sources:ResearchSource[];
 findings:ResearchCandidate[];
 gaps:{agent:ResearchRole;reason:string}[];
};
export type ResearchSnapshot={
 market:'BR';brand:string;model:string;version:string;model_year:number;
 product_id:number|null;mmv_id:string|null;canonical_snapshot_ref:string;
 previous_batch_id:string|null;approved_facts:Record<string,unknown>;
 pending_findings:unknown[];known_sources:string[];
};
const sha=(v:string)=>createHash('sha256').update(v).digest('hex');
const obj=(value:unknown):value is Record<string,unknown>=>
 typeof value==='object'&&value!==null&&!Array.isArray(value);
const nonempty=(v:unknown,max:number):v is string=>
 typeof v==='string'&&v.trim().length>0&&v.length<=max;
const official=(raw:string):boolean=>{
 try{
  const u=new URL(raw);
  return u.protocol==='https:'&&!u.username&&!u.password&&!u.port&&
   !u.hash&&!u.search&&!/^(localhost|127\.|10\.|192\.168\.|169\.254\.)/u.test(u.hostname)&&
   u.hostname.includes('.');
 }catch{return false}
};
export function makeResearchBatch(
 draft:ResearchDraft,snapshot:ResearchSnapshot,
 meta:{batchId:string;createdAt:string;model:string;usage:{inputTokens:number;outputTokens:number;webSearches:number};estimatedCostUsd:number|null},
):Record<string,unknown>{
 if(!nonempty(snapshot.brand,100)||!nonempty(snapshot.model,100)||
  !nonempty(snapshot.version,100)||!Number.isInteger(snapshot.model_year)||
  snapshot.model_year<2020||snapshot.model_year>2100||
  !nonempty(snapshot.canonical_snapshot_ref,200)||
  !nonempty(meta.batchId,120)||!Number.isFinite(Date.parse(meta.createdAt))||
  !Array.isArray(draft.sources)||draft.sources.length>60||
  !Array.isArray(draft.findings)||draft.findings.length>100||
  !Array.isArray(draft.gaps)||draft.gaps.length>40)
  throw Error('RESEARCH_BATCH_INPUT_INVALID');
 const sources:Record<string,unknown>[]=[];
 const byUrl=new Map<string,string>();
 for(const item of draft.sources){
  if(!item||!nonempty(item.url,1500)||!official(item.url)||
   !nonempty(item.source_type,90)||!nonempty(item.scope,180)||
   !nonempty(item.source_excerpt,1000))
   throw Error('RESEARCH_SOURCE_INVALID');
  if(byUrl.has(item.url))continue;
  const id='s'+String(sources.length+1).padStart(3,'0');
  byUrl.set(item.url,id);
  sources.push({id,url:item.url,source_type:item.source_type,
   market:snapshot.market,verification:'DISCOVERED',
   variant_scope:'UNVERIFIED',capabilities:[],
   retrieved_at:null,content_sha256:null,notes:item.scope});
 }
 const findings:Record<string,unknown>[]=[];
 const fingerprints=new Set<string>();
 for(const item of draft.findings){
  if(!item||!RESEARCH_ROLES.includes(item.agent)||
   !nonempty(item.finding_type,90)||!nonempty(item.field,140)||
   !nonempty(item.raw_value,500)||!nonempty(item.source_url,1500)||
   !nonempty(item.source_excerpt,1000)||typeof item.notes!=='string'||
   item.notes.length>1000||!(item.unit===null||nonempty(item.unit,80)))
   throw Error('RESEARCH_FINDING_INVALID');
  const sourceId=byUrl.get(item.source_url);
  if(!sourceId)throw Error('RESEARCH_EVIDENCE_REF_MISSING');
  const subject={market:snapshot.market,brand:snapshot.brand,
   model:snapshot.model,version:snapshot.version,model_year:snapshot.model_year,
   product_id:snapshot.product_id,mmv_id:snapshot.mmv_id};
  const proposal={field:item.field,raw_value:item.raw_value,unit:item.unit,
   notes:item.notes,source_excerpt:item.source_excerpt};
  // Proposal identity excludes prose, URLs and excerpts, which often change
  // between searches. New evidence should revise a finding, not duplicate it.
  const fingerprint=sha(JSON.stringify([
   item.agent,snapshot.market,subject,item.finding_type,
   item.field.trim().toLowerCase(),item.raw_value.trim(),
   item.unit?.trim().toLowerCase()??null,
  ]));
  if(fingerprints.has(fingerprint))continue;
  fingerprints.add(fingerprint);
  findings.push({fingerprint,agent:item.agent,finding_type:item.finding_type,
   subject,proposal,evidence_refs:[sourceId],depends_on:[],
   disposition:'REVIEW_REQUIRED'});
 }
 const gaps=draft.gaps.map(g=>{
  if(!g||!RESEARCH_ROLES.includes(g.agent)||!nonempty(g.reason,500))
   throw Error('RESEARCH_GAP_INVALID');
  return g;
 });
 const pipeline=RESEARCH_ROLES.map(agent=>({
  agent,status:findings.some(f=>f.agent===agent)?'FINDINGS_FOR_REVIEW':
   gaps.some(g=>g.agent===agent)?'NEEDS_RESEARCH':'NO_NEW_FINDINGS',
 }));
 const batch={
  format:'CC_RESEARCH_BATCH',schema_version:'1.0.0',
  batch_id:meta.batchId,created_at:meta.createdAt,market:'BR',
  mode:'SHADOW_REVIEW_ONLY',
  producer:{kind:'AI_RESEARCH_ORCHESTRATOR',model:meta.model,
   estimated_cost_usd:meta.estimatedCostUsd,usage:meta.usage},
  schedule_hint:{frequency_hours:6,enabled:false},
  input_checkpoint:{previous_batch_id:snapshot.previous_batch_id,
   canonical_snapshot_ref:snapshot.canonical_snapshot_ref,
   reviewed_snapshot_only:true},
  pipeline,sources,findings,
  coverage:{vehicle_scope:{market:'BR',brand:snapshot.brand,model:snapshot.model,
    version:snapshot.version,model_year:snapshot.model_year,
    product_id:snapshot.product_id,mmv_id:snapshot.mmv_id},
    coverage_of_complete_vehicle:'NOT_MEASURED',gaps},
  next_scan:{unresolved:gaps,checkpoint_status:'AWAITING_IMPORT_RECEIPT'},
  import_policy:{on_duplicate:'SKIP_UNCHANGED',canonical_writes:false,
   automatic_approvals:false,require_all_evidence_refs_exist:true,
   never_use_pending_findings_as_canonical_truth:true,
   commit_checkpoint_only_after_successful_import:true},
  summary:{findings:findings.length,sources:sources.length,
   paid_ai_calls:meta.model==='FIXTURE_ONLY'?0:1,
   canonical_writes:0,status:'RESEARCH_ONLY_NOT_IMPORTED'},
 };
 return batch;
}
export function assertResearchBatch(value:unknown):void{
 if(!obj(value)||value.format!=='CC_RESEARCH_BATCH'||
   value.schema_version!=='1.0.0'||value.mode!=='SHADOW_REVIEW_ONLY'||
   !Array.isArray(value.sources)||!Array.isArray(value.findings)||
   !obj(value.import_policy)||value.import_policy.canonical_writes!==false||
   value.import_policy.automatic_approvals!==false)
  throw Error('RESEARCH_BATCH_OUTPUT_INVALID');
 const ids=new Set(value.sources.map((s:unknown)=>obj(s)?s.id:null));
 if(ids.has(null)||ids.size!==value.sources.length||
   value.findings.some((f:unknown)=>!obj(f)||!Array.isArray(f.evidence_refs)||
    f.evidence_refs.some((id:unknown)=>!ids.has(id))||
    f.disposition!=='REVIEW_REQUIRED'))
  throw Error('RESEARCH_BATCH_OUTPUT_INVALID');
}
