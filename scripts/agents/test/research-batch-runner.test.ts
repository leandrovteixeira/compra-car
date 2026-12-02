import {describe,it,expect} from 'vitest';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {runResearchBatch} from '../research-batch-runner';
import {assertResearchBatch,makeResearchBatch,RESEARCH_ROLES,
 type ResearchDraft,type ResearchSnapshot} from '../research-batch-contract';

const snapshot:ResearchSnapshot={
 market:'BR',brand:'Leapmotor',model:'B10',version:'Ultra-Híbrido',model_year:2027,
 product_id:1237,mmv_id:'3c69265e-176d-4e2e-bab7-2bb026c6eadf',
 canonical_snapshot_ref:'QA_ONLY_FIXTURE',previous_batch_id:null,
 approved_facts:{},pending_findings:[],known_sources:[],
};
const source='https://www.leapmotor.com.br/b10/monte.html';
const claim={agent:'SPEC_INTELLIGENCE' as const,finding_type:'UNMATCHED_SPEC',
 field:'battery capacity',raw_value:'18,8',unit:'kWh',source_url:source,
 source_excerpt:'Uma bateria de 18,8 kWh',notes:'review only'};
const draft:ResearchDraft={sources:[{url:source,source_type:'CONFIGURATOR',
 scope:'Brazilian B10 REEV not selected',source_excerpt:'B10 models'}],
 findings:[claim],gaps:[{agent:'BRAND_CONNECTOR',reason:'Trim unverified'}]};
const meta={batchId:'batch-1',createdAt:'2026-12-02T18:00:00Z',
 model:'FIXTURE_ONLY',usage:{inputTokens:0,outputTokens:0,webSearches:0},
 estimatedCostUsd:null};
describe('Unified research batch — deterministic QA gate',()=>{
 it('emits one TXT/JSON with all seven roles and no automatic canonical writes',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'cc-research-'));
  try{
   const produced=await runResearchBatch({fixtureMode:true,outDir:dir,
    now:new Date('2026-12-02T18:00:00Z')});
   const result=JSON.parse(await readFile(produced.path,'utf8'));
   assertResearchBatch(result);
   expect(result.mode).toBe('SHADOW_REVIEW_ONLY');
   expect(result.pipeline.map((p:{agent:string})=>p.agent)).toEqual([...RESEARCH_ROLES]);
   expect(result.import_policy).toMatchObject({
    canonical_writes:false,automatic_approvals:false,
    commit_checkpoint_only_after_successful_import:true});
   expect(result.findings.length).toBeGreaterThan(0);
   expect(result.summary.paid_ai_calls).toBe(0);
  }finally{await rm(dir,{recursive:true,force:true})}
 });
 it('deduplicates identical findings and keeps fingerprint stable across cycles',()=>{
  const one=makeResearchBatch({...draft,findings:[claim,claim]},snapshot,meta);
  const two=makeResearchBatch(draft,snapshot,{...meta,batchId:'batch-2'});
  const findings=one.findings as {fingerprint:string}[];
  expect(findings).toHaveLength(1);
  expect(findings[0]?.fingerprint).toBe(
   (two.findings as {fingerprint:string}[])[0]?.fingerprint);
 });
 it('keeps identity stable when the LLM rewords notes or quotations',()=>{
  const first=makeResearchBatch(draft,snapshot,meta);
  const changed=makeResearchBatch({...draft,findings:[{
   ...claim,notes:'different summary from next scan',
   source_excerpt:'Bateria declarada como 18,8 kWh',
  }]},snapshot,{...meta,batchId:'batch-3'});
  expect((first.findings as {fingerprint:string}[])[0]?.fingerprint)
   .toBe((changed.findings as {fingerprint:string}[])[0]?.fingerprint);
 });
 it('blocks hallucinated evidence references',()=>{
  expect(()=>makeResearchBatch({...draft,findings:[{...claim,
    source_url:'https://unverified.example/spec'}]},snapshot,meta))
   .toThrow('RESEARCH_EVIDENCE_REF_MISSING');
 });
 it('rejects invalid URL schemes and query/fragment-laden source keys',()=>{
  for(const bad of ['http://www.leapmotor.com.br/b10',
   'https://www.leapmotor.com.br/b10?token=abc',
   'https://www.leapmotor.com.br/b10#ev',
   'https://127.0.0.1/private']){
   expect(()=>makeResearchBatch({...draft,
    sources:[{...draft.sources[0]!,url:bad}]},snapshot,meta))
    .toThrow('RESEARCH_SOURCE_INVALID');
  }
 });
 it('refuses any imported candidate claiming autoapproval',()=>{
  const batch=makeResearchBatch(draft,snapshot,meta);
  (batch.import_policy as Record<string,unknown>).automatic_approvals=true;
  expect(()=>assertResearchBatch(batch)).toThrow('RESEARCH_BATCH_OUTPUT_INVALID');
 });
 it('does not trust previous pending FIPE mappings or BEV specs as approved facts',()=>{
  const batch=makeResearchBatch(draft,{...snapshot,
   pending_findings:[{code:'305004-1',status:'PENDING'}]},meta);
  expect(batch.input_checkpoint).toMatchObject({reviewed_snapshot_only:true});
  expect((batch.findings as {disposition:string}[])[0]?.disposition)
   .toBe('REVIEW_REQUIRED');
 });
});
