/** QA-only operator PDF intake: one uploaded document => one Spec Agent review run.
 * No autoapproval, canonical value write or MY derivation from filenames.
 */
import {createHash,randomUUID} from 'node:crypto';
import {extractManufacturerPdfClaims27} from '@compra-car/adapter-openai';
import {classifySupervisedSpecClaims27,
 type SupervisedSpecCatalog27,type SupervisedSpecAlias27} from '@compra-car/core/agents';
import type {AgentRunBundle,AgentObject} from '@compra-car/core/agent-platform';
import {AgentPlatformSupabaseAdapter,createLegacySupabaseClient} from '@compra-car/adapter-supabase';
type Db=ReturnType<typeof createLegacySupabaseClient>;
type Source=Readonly<{productId:number;bucket:string;path:string;sha256:string;
 fileName:string;mimeType:string;size:number}>;
const sha=(text:string)=>createHash('sha256').update(text).digest('hex');

function validateSource(s:Source):void{
 if(!s||!Number.isSafeInteger(s.productId)||s.productId<1||
  s.bucket!=='import-engine-documents'||
  !/^agent-spec-inbox\/[1-9][0-9]*\/[a-f0-9]{64}\.pdf$/u.test(s.path)||
  s.path.split('/')[1]!==String(s.productId)||
  !/^[a-f0-9]{64}$/u.test(s.sha256)||
  !s.path.endsWith('/'+s.sha256+'.pdf')||
  !s.fileName||s.fileName.length>200||
  s.mimeType!=='application/pdf'||!Number.isSafeInteger(s.size)||
  s.size<512||s.size>12*1024*1024)
  throw Error('SPEC_INBOX_SOURCE_INVALID');
}
export async function runInboxSpecDocument(input:{
 db:Db;jobId:string;createdAt:string;source:Source;
 apiKey:string;brand:string;market:string;maxCostUsd:number;
}):Promise<{runId:string;extracted:number;reviewFindings:number;costUsd:number}>{
 const {db,source:s}=input;
 validateSource(s);
 if(input.market!=='BR'||!/^[a-f0-9-]{36}$/iu.test(input.jobId)||
  !input.apiKey?.trim())throw Error('SPEC_INBOX_JOB_INVALID');
 const {data:product,error:productError}=await db.from('products')
  .select('id,brand,model,version,model_year,mmv_id')
  .eq('id',s.productId).maybeSingle();
 if(productError||!product||!product.mmv_id||product.brand!==input.brand||
  !product.model||!product.version||!Number.isInteger(Number(product.model_year)))
  throw Error('SPEC_INBOX_TARGET_NOT_FOUND');
 const downloaded=await db.storage.from(s.bucket).download(s.path);
 if(downloaded.error||!downloaded.data)throw Error('SPEC_INBOX_DOWNLOAD_FAILED');
 const bytes=new Uint8Array(await downloaded.data.arrayBuffer());
 if(bytes.length!==s.size||createHash('sha256').update(bytes).digest('hex')!==s.sha256||
  Buffer.from(bytes.subarray(0,4)).toString('ascii')!=='%PDF')
  throw Error('SPEC_INBOX_SOURCE_HASH_MISMATCH');
 const {data:rawCatalog,error:catalogError}=await db.from('specs')
  .select('id,code,type,display_pt,detail_pt,detail,unit')
  .eq('is_active',true).limit(2000);
 if(catalogError||!rawCatalog?.length)throw Error('SPEC_INBOX_CATALOG_UNAVAILABLE');
 const catalog:SupervisedSpecCatalog27[]=rawCatalog.map(row=>({
  id:String(row.id),code:String(row.code),
  label:String(row.display_pt??row.detail_pt??row.detail??''),
  kind:row.type,unit:row.unit??null,
 }));
 const {data:rawAliases,error:aliasError}=await db.from('spec_field_aliases')
  .select('alias,target_spec_id,value_type,locale,source_context_key,status')
  .eq('locale','pt-BR').eq('status','CONFIRMED').limit(2000);
 if(aliasError)throw Error('SPEC_INBOX_ALIAS_UNAVAILABLE');
 const byId=new Map(catalog.map(x=>[x.id,x]));
 const aliases:SupervisedSpecAlias27[]=(rawAliases??[]).flatMap(row=>{
  const target=byId.get(String(row.target_spec_id));
  if(!target||target.kind!==row.value_type||
    ![String(product.brand).toUpperCase(),'GLOBAL'].includes(
     String(row.source_context_key).toUpperCase()))return [];
  return [{label:String(row.alias),specCode:target.code,approved:true}];
 });
 const now=new Date().toISOString();
 const sourceUrl='https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/'
  +s.bucket+'/'+s.path;
 const extracted=await extractManufacturerPdfClaims27({
  source:{brand:String(product.brand),model:String(product.model),
   version:String(product.version),modelYear:Number(product.model_year),
   sourceUrl,bytes,operatorUploaded:true},
  apiKey:input.apiKey,maxCostUsd:input.maxCostUsd,
  onUsage:async usage=>{
   const {error}=await db.from('agent_ai_usage_events').insert({
    job_id:input.jobId,agent_type:'SPEC_INTELLIGENCE',market:'BR',
    brand:input.brand,provider:'openai',model:usage.model,
    input_tokens:usage.inputTokens,output_tokens:usage.outputTokens,
    total_tokens:usage.inputTokens+usage.outputTokens,web_search_count:0,
    estimated_cost_usd:usage.estimatedCostUsd,reason:'USER_INBOX_PDF_SPEC_CLAIMS'
   });
   if(error)throw Error('SPEC_INBOX_USAGE_WRITE_FAILED');
  }
 });
 const extraction={
  claims:extracted.claims,documentYearEvidence:extracted.declaredYearEvidence,
  documentIdentityEvidence:extracted.declaredVersionEvidence,
  changeEvidence:'Document attested for variant only; MY change monitoring required',
  costUsd:extracted.estimatedCostUsd
 };
 const observations=classifySupervisedSpecClaims27({
  brand:String(product.brand),model:String(product.model),
  version:String(product.version),modelYear:Number(product.model_year),
  documentSha256:s.sha256,
  claims:extraction.claims.map(c=>({
   ordinal:c.ordinal,page:c.page,label:c.label,rawLabel:c.rawLabel,
   kind:c.kind,unit:c.unit,rawValue:c.rawValue
  })),catalog,aliases,
 });
 const evidenceByOrdinal=new Map(extraction.claims.map(c=>[c.ordinal,c]));

 const findings:AgentRunBundle['findings']=observations.filter(o=>o.requiresReview)
  .map(o=>{
   const claim=evidenceByOrdinal.get(o.ordinal)!;
   const id=randomUUID();
   return {
    finding:{
     id,runId:input.jobId,findingType:'UNMATCHED_SPEC',
     fingerprint:o.fingerprint,
     subjectKey:JSON.stringify(['BR',s.productId,product.model_year,s.sha256,o.ordinal]),
     title:(String(product.brand)+' '+String(product.model)+' · '+o.label).slice(0,500),
     summary:o.status==='SPEC_NEW'?'New field candidate from operator document':
      'Potential canonical match from operator document requires review',
     confidence:null,requiresReview:true,
     subject:{brand:product.brand,model:product.model,
      officialVersionLabel:product.version,productId:s.productId,
      modelYear:Number(product.model_year)} as AgentObject,
     proposal:{action:o.status,reviewOnly:true,sourceLabel:o.label,
      rawValue:o.rawValue,inputUnit:claim.unit,kind:o.kind,
      candidateCodes:[...o.candidateCodes],sourcePage:claim.page} as AgentObject,
     payload:{reasonCode:o.status,sourceUrl,sourceDocumentSha256:s.sha256,
      sourceExcerpt:claim.sourceExcerpt,sourcePage:claim.page,
      sourceFileName:s.fileName,sourceAuthority:'OPERATOR_UPLOADED_UNVERIFIED',
      documentedMyEvidence:extraction.documentYearEvidence,
      carryover:'REVIEW_REQUIRED_NO_AUTO_MY_INFERENCE',
      documentChangeEvidence:extraction.changeEvidence,
      canonicalWrites:false,productSpecWrites:false} as AgentObject,
     createdAt:now,updatedAt:now,
    },
    evidence:[{
     id:randomUUID(),findingId:id,sourceType:'OPERATOR_DOCUMENT',
     sourceUrl,sourceDomain:'shfsjyjxmgwnlexmdkcs.supabase.co',
     title:s.fileName,excerpt:claim.sourceExcerpt.slice(0,500),
     evidenceFingerprint:sha(s.sha256+':'+o.ordinal+':'+claim.sourceExcerpt),
     metadata:{sourceSha256:s.sha256,sourceBucket:s.bucket,
      sourcePath:s.path,page:claim.page,modelYear:Number(product.model_year),
      documentModelYearEvidence:extraction.documentYearEvidence,
      sourceScope:'USER_DOCUMENT_QA_REVIEW_ONLY'},
     capturedAt:now,createdAt:now,
    }]
   };
  });
 const run:AgentRunBundle['run']={
  id:input.jobId,agentType:'SPEC_INTELLIGENCE',status:'COMPLETED',
  market:'BR',brand:String(product.brand),provider:'openai',
  runMode:'OPERATOR_DOCUMENT_INBOX_REVIEW',
  schemaVersion:'SPEC-DOC-INBOX.1',
  startedAt:input.createdAt,completedAt:now,
  input:{productId:s.productId,modelYear:Number(product.model_year),
   sourceSha256:s.sha256,sourceBucket:s.bucket,sourcePath:s.path,
   sourceFileName:s.fileName},
  summary:{extractedClaims:extraction.claims.length,
   reviewFindings:findings.length,
   newSpecCandidates:observations.filter(o=>o.status==='SPEC_NEW').length,
   ambiguousSpecCandidates:observations.filter(o=>o.status==='SPEC_AMBIGUOUS').length,
   approvedAliasMatches:observations.filter(o=>o.status==='MATCHED_ALIAS').length,
   documentIdentityEvidence:extraction.documentIdentityEvidence,
   documentYearEvidence:extraction.documentYearEvidence,
   documentChangeEvidence:extraction.changeEvidence,
   modelYearApplicability:'CARRYOVER_REVIEW_REQUIRED',
   coverageStatus:'DOCUMENT_ONLY_NOT_COMPLETE_VEHICLE',
   aiCalls:1,estimatedCostUsd:extraction.costUsd,
   canonicalWrites:false,productSpecWrites:false},
  configSnapshot:{qaOnly:true,sourceAuthority:'OPERATOR_UPLOADED_UNVERIFIED',
   sourceKind:'PDF',reviewOnly:true},
  error:null,sourceCommitSha:null,createdBy:null,createdAt:now,updatedAt:now
 };
 await new AgentPlatformSupabaseAdapter(db).persistRunBundle({run,findings});
 return {runId:input.jobId,extracted:extraction.claims.length,
  reviewFindings:findings.length,costUsd:extraction.costUsd};
}
