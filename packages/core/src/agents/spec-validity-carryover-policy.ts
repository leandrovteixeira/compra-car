/** S27F Spec Validity and Carry-over Policy.
 * A verified manufacturer source remains effective for the same canonical MMV
 * until a verified generation/facelift/variant event or spec-specific override.
 * PDF publication year is never inferred to be a model year.
 * Pure, side-effect-free. Never copies a sibling MMV's values.
 */
export type SpecValidityStatus27F='CARRYOVER_ELIGIBLE'|'DIRECT_SOURCE_VALID'|'SOURCE_ATTESTATION_REQUIRED'|'IDENTITY_MISMATCH'|'BEFORE_EFFECTIVE_MY'|'AFTER_SOURCE_EXPIRY'|'MONITORING_GAP'|'GENERATION_CHANGE_BLOCKED'|'FACELIFT_REVALIDATION_REQUIRED'|'VERSION_CHANGE_BLOCKED'|'SPEC_OVERRIDE_SUPERSEDED'|'UNVERIFIED_CHANGE_PENDING'|'SPEC_SOURCE_MISSING';
export type SpecValidityScope27F=Readonly<{
 market:string;brand:string;model:string;mmvId:string;generationKey:string;
 effectiveFromMy:number;effectiveUntilMy:number|null;checkedThroughMy:number;
 validityStatus:'VERIFIED'|'PENDING'|'REVOKED';
 sourceSha256:string;versionLabel:string;
}>;
export type SpecChangeEvent27F=Readonly<{
 mmvId:string;effectiveMy:number;
 kind:'NEW_GENERATION'|'FACELIFT'|'VERSION_RECONFIGURATION'|'SPEC_OVERRIDE';
 specId:number|null;
 status:'CONFIRMED'|'PENDING'|'REJECTED';
}>;
export type SpecValidityDecision27F=Readonly<{
 status:SpecValidityStatus27F;
 inheritedFromMy:number|null;
 effectiveUntilMy:number|null;
 mayReuseCanonicalAlias:boolean;
 mayApplyProductValue:boolean;
 reason:string;
}>;
const validMy=(y:number)=>Number.isInteger(y)&&y>=1990&&y<=2100;
export function resolveSpecValidity27F(input:{
 scope:SpecValidityScope27F|null;
 target:Readonly<{market:string;brand:string;model:string;mmvId:string;modelYear:number;generationKey:string}>;
 specId:number;
 changes:readonly SpecChangeEvent27F[];
 sourceClaimVerified:boolean;
 sourceKind:'PDF_MATRIX'|'HTML_MY'|'OEM_BULLETIN';
}):SpecValidityDecision27F{
 const result=(status:SpecValidityStatus27F,reason:string=status):SpecValidityDecision27F=>({
  status,inheritedFromMy:status==='CARRYOVER_ELIGIBLE'?input.scope!.effectiveFromMy:null,
  effectiveUntilMy:input.scope?.effectiveUntilMy??null,
  mayReuseCanonicalAlias:status==='CARRYOVER_ELIGIBLE'||status==='DIRECT_SOURCE_VALID',
  // Source applicability alone is not enough for auto-write: a verified
  // *per-row* claim and canonical mapping must be validated separately.
  mayApplyProductValue:false,reason
 });
 const s=input.scope,t=input.target;
 if(!s||s.validityStatus!=='VERIFIED'||!input.sourceClaimVerified)
  return result('SOURCE_ATTESTATION_REQUIRED');
 if(!Number.isSafeInteger(input.specId)||input.specId<=0||
  !validMy(t.modelYear)||!validMy(s.effectiveFromMy)||
  (s.effectiveUntilMy!==null&&!validMy(s.effectiveUntilMy))||
  !s.sourceSha256.match(/^[a-f0-9]{64}$/u))
  return result('SOURCE_ATTESTATION_REQUIRED','SOURCE_OR_TARGET_INVALID');
 if(!t.mmvId||t.mmvId!==s.mmvId||!t.generationKey||
   t.generationKey!==s.generationKey||
   t.market.trim().toUpperCase()!==s.market.trim().toUpperCase()||
   t.brand.trim().toUpperCase()!==s.brand.trim().toUpperCase()||
   t.model.trim().toUpperCase()!==s.model.trim().toUpperCase())
  return result('IDENTITY_MISMATCH');
 if(t.modelYear<s.effectiveFromMy)return result('BEFORE_EFFECTIVE_MY');
 if(s.effectiveUntilMy!==null&&t.modelYear>s.effectiveUntilMy)
  return result('AFTER_SOURCE_EXPIRY');
 if(!validMy(s.checkedThroughMy)||s.checkedThroughMy<t.modelYear)
  return result('MONITORING_GAP','NO_VERIFIED_GENERATION_MONITORING_FOR_TARGET_MY');
 const relevant=input.changes.filter(c=>c.mmvId===s.mmvId&&
   c.effectiveMy>s.effectiveFromMy&&c.effectiveMy<=t.modelYear&&
   validMy(c.effectiveMy)&&
   (c.kind!=='SPEC_OVERRIDE'||c.specId===input.specId));
 if(relevant.some(c=>c.status==='PENDING'))
  return result('UNVERIFIED_CHANGE_PENDING');
 const confirmed=relevant.filter(c=>c.status==='CONFIRMED');
 if(confirmed.some(c=>c.kind==='NEW_GENERATION'))
  return result('GENERATION_CHANGE_BLOCKED');
 if(confirmed.some(c=>c.kind==='FACELIFT'))
  return result('FACELIFT_REVALIDATION_REQUIRED');
 if(confirmed.some(c=>c.kind==='VERSION_RECONFIGURATION'))
  return result('VERSION_CHANGE_BLOCKED');
 if(confirmed.some(c=>c.kind==='SPEC_OVERRIDE'))
  return result('SPEC_OVERRIDE_SUPERSEDED');
 return result(t.modelYear===s.effectiveFromMy?'DIRECT_SOURCE_VALID':'CARRYOVER_ELIGIBLE');
}
/** A source-validity decision does not replace numeric, availability, alias
 * and conflict checks from S27E. Keep it as an independent admission gate.
 */
export function mayApplyCarriedSpec27F(input:{
 validity:SpecValidityDecision27F;
 sourceRowQuality:'VERIFIED'|'UNVERIFIED'|'AMBIGUOUS';
 aliasStatus:'CONFIRMED'|'MISSING'|'CONFLICT';
 modelYearCanonical:boolean;
 hasValueConflict:boolean;
}):boolean{
 return input.validity.mayReuseCanonicalAlias&&
  input.sourceRowQuality==='VERIFIED'&&input.aliasStatus==='CONFIRMED'&&
  input.modelYearCanonical&&!input.hasValueConflict;
}
