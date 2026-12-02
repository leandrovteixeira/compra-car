/** S27E approved scoped aliases may eliminate repeated vocabulary review.
 * Source quality, target identity and value remain independent per product/MY.
 * Pure preflight — a database transaction must recheck every condition at commit.
 */
import {normalizeAliasLabel} from '../agent-platform/canonical-alias-contract';

export type ReusableSpecValue27=Readonly<{
 productId:number;modelYear:number;brand:string;version:string;
 rawLabel:string;kind:'binary'|'numeric'|'scale';
 rawValue:string|null;unit:string|null;
 availability:'STANDARD'|'OPTIONAL'|'NOT_AVAILABLE'|'UNKNOWN';
 sourceQuality:'CORROBORATED'|'SOURCE_AMBIGUOUS'|'PDF_ONLY_UNVERIFIED';
 pdfSha256:string;htmlSha256:string;
 sourceIdentityVerified:boolean;sourceOrdinal:number;
}>;
export type ApprovedScopedSpecAlias27=Readonly<{
 id:string;label:string;locale:string;categoryKey:string;
 contextKey:string;kind:'binary'|'numeric'|'scale';
 status:'CONFIRMED'|'REVOKED';targetSpecId:number;decisionId:string;
}>;
export type ReusableCanonicalSpec27=Readonly<{
 id:number;kind:'binary'|'numeric'|'scale';unit:string|null;active:boolean;
 categoryKey:string;label:string;displayUnit:string|null;displayMultiplier:number;
}>;
export type ReuseResult27=Readonly<{
 productId:number;modelYear:number;sourceOrdinal:number;rawLabel:string;
 decision:'AUTO_APPLY_ELIGIBLE'|'REVIEW_REQUIRED'|'SKIP_ALREADY_APPLIED';
 reason:string;specId:number|null;value:number|null;isPresent:boolean|null;
 sourceDocumentSha256:string;
}>;
const sha=(s:string)=>/^[a-f0-9]{64}$/u.test(s);
const key=(label:string)=>normalizeAliasLabel(label);
const normalizedUnit=(unit:string|null)=>(unit??'').trim().toLowerCase();
/** Data is stored in the canonical unit, display conversion is a separate contract. */
export function isSupportedSpecDisplayConversion27(spec:ReusableCanonicalSpec27):boolean{
 const storage=normalizedUnit(spec.unit);
 const presentation=normalizedUnit(spec.displayUnit)||storage;
 const m=spec.displayMultiplier;
 if(!Number.isFinite(m)||m<=0)return false;
 const approximate=(target:number)=>Math.abs(m-target)<1e-8;
 if(storage===presentation)return approximate(1);
 if(storage==='nm'&&presentation==='kgfm')
  return approximate(0.101971621297793);
 if((storage==='inch'||storage==='in')&&(presentation==='pol'||presentation==='polegada'||presentation==='polegadas'))
  return approximate(1);
 if(storage==='years'&&(presentation==='anos'||presentation==='ano'))
  return approximate(1);
 return false;
}
export function isConsistentSpecDisplayLabel27(spec:ReusableCanonicalSpec27):boolean{
 if(spec.kind!=='numeric')return true;
 if(!isSupportedSpecDisplayConversion27(spec))return false;
 const label=spec.label.normalize('NFKD').replace(/[\u0300-\u036f]/gu,'').toLowerCase();
 const display=normalizedUnit(spec.displayUnit)||normalizedUnit(spec.unit);
 // Explicit unit text must match the unit used by the presentation layer.
 if(/(?:kgf[.\s-]*m|kgfm)/u.test(label)&&display!=='kgfm')return false;
 if(/\bnm\b/u.test(label)&&display!=='nm')return false;
 if(/\b(?:polegadas?|inches)\b/u.test(label)&&
   !['inch','in','pol','polegada','polegadas'].includes(display))return false;
 if(/\bmm\b/u.test(label)&&display!=='mm')return false;
 return true;
}
export function planApprovedSpecAliasReuse27(input:{
 observations:readonly ReusableSpecValue27[];
 aliases:readonly ApprovedScopedSpecAlias27[];
 canonicalSpecs:readonly ReusableCanonicalSpec27[];
 /** Existing selected values are per vehicle, MY, spec, and measurement method. */
 existingSelections:readonly {productId:number;modelYear:number;specId:number}[];
 locale:'pt-BR';brand:string;
}):readonly ReuseResult27[]{
 const catalog=new Map(input.canonicalSpecs.map(s=>[s.id,s]));
 return input.observations.map(o=>{
  const result=(decision:ReuseResult27['decision'],reason:string,
   specId:number|null=null,value:number|null=null,isPresent:boolean|null=null):ReuseResult27=>({
    productId:o.productId,modelYear:o.modelYear,sourceOrdinal:o.sourceOrdinal,
    rawLabel:o.rawLabel,decision,reason,specId,value,isPresent,
    sourceDocumentSha256:o.pdfSha256
   });
  if(!Number.isSafeInteger(o.productId)||o.productId<1||
    !Number.isInteger(o.modelYear)||o.modelYear<2000||o.modelYear>2100||
    !Number.isInteger(o.sourceOrdinal)||o.sourceOrdinal<1||
    !o.version.trim()||!o.brand.trim()||
    !sha(o.pdfSha256)||!sha(o.htmlSha256)||!o.rawLabel.trim())
   return result('REVIEW_REQUIRED','SOURCE_OR_TARGET_INVALID');
  if(input.brand.trim().toUpperCase()!==o.brand.trim().toUpperCase()||
    !o.sourceIdentityVerified)
   return result('REVIEW_REQUIRED','MODEL_VERSION_YEAR_NOT_VERIFIED');
  if(o.sourceQuality!=='CORROBORATED')
   return result('REVIEW_REQUIRED','SOURCE_QUALITY_UNVERIFIED');
  if(o.availability==='OPTIONAL'||o.availability==='UNKNOWN')
   return result('REVIEW_REQUIRED','AVAILABILITY_UNRESOLVED');
  // Compare exact scoped label only; a normalized suggestion is not approval.
  const aliases=input.aliases.filter(a=>a.status==='CONFIRMED'&&
    a.locale===input.locale&&a.contextKey===input.brand.toUpperCase()&&
    a.kind===o.kind&&a.decisionId.trim()&&key(a.label)===key(o.rawLabel));
  const targets=[...new Set(aliases.map(a=>a.targetSpecId))];
  if(targets.length===0)return result('REVIEW_REQUIRED','NO_APPROVED_SCOPED_ALIAS');
  if(targets.length!==1)return result('REVIEW_REQUIRED','CONFLICTING_APPROVED_ALIASES');
  const spec=catalog.get(targets[0]!);
  if(!spec||!spec.active||spec.kind!==o.kind||
    aliases.some(a=>a.categoryKey!==spec.categoryKey))
   return result('REVIEW_REQUIRED','CANONICAL_SCOPE_OR_TYPE_MISMATCH');
  if(spec.kind==='scale')return result('REVIEW_REQUIRED','SCALE_OPTION_NOT_RESOLVED');
  // Validate the stored-unit -> displayed-unit conversion (not equality).
  if(spec.kind==='numeric'&&!isConsistentSpecDisplayLabel27(spec))
   return result('REVIEW_REQUIRED','CANONICAL_DISPLAY_UNIT_CONFLICT');
  let value:number|null=null,isPresent:boolean|null=null;
  if(spec.kind==='numeric'){
   if(o.availability!=='STANDARD'||o.rawValue===null||
      !/^-?\d+(?:[.,]\d+)?$/u.test(o.rawValue.trim())||
      normalizedUnit(o.unit)!==normalizedUnit(spec.unit))
    return result('REVIEW_REQUIRED','NUMERIC_VALUE_OR_UNIT_MISMATCH');
   value=Number(o.rawValue.replace(',','.'));
   if(!Number.isFinite(value))return result('REVIEW_REQUIRED','NUMERIC_VALUE_INVALID');
  }else{
   if(o.rawValue!==null)return result('REVIEW_REQUIRED','BINARY_VALUE_CONFLICT');
   isPresent=o.availability==='STANDARD';
  }
  if(input.existingSelections.some(s=>s.productId===o.productId&&
    s.modelYear===o.modelYear&&s.specId===spec.id))
   return result('SKIP_ALREADY_APPLIED','ALREADY_HAS_SELECTED_VALUE',spec.id,value,isPresent);
  return result('AUTO_APPLY_ELIGIBLE','APPROVED_ALIAS_AND_SOURCE_VERIFIED',spec.id,value,isPresent);
 });
}
