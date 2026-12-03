import {describe,it,expect} from 'vitest';
import {resolveSpecValidity27F,mayApplyCarriedSpec27F,type SpecValidityScope27F,type SpecChangeEvent27F} from '../src/agents/spec-validity-carryover-policy';
const mmv='c94d3f9e-79eb-41e8-8700-90743fa6ab77';
const scope:SpecValidityScope27F={market:'BR',brand:'Ford',model:'Ranger',
 mmvId:mmv,generationKey:'ford-ranger-generation-verified',
 effectiveFromMy:2025,effectiveUntilMy:null,checkedThroughMy:2027,validityStatus:'VERIFIED',
 sourceSha256:'a'.repeat(64),versionLabel:'XLS 3.0 4x4 V6'};
const target={market:'BR',brand:'Ford',model:'Ranger',mmvId:mmv,
 modelYear:2027,generationKey:scope.generationKey};
const run=(changes:SpecChangeEvent27F[]=[],other:Partial<Parameters<typeof resolveSpecValidity27F>[0]>={})=>
 resolveSpecValidity27F({scope,target,specId:208,changes,
 sourceClaimVerified:true,sourceKind:'PDF_MATRIX',...other});
describe('S27F official-spec carryover validity',()=>{
 it('inherits a verified MY2025 source into MY2026/MY2027 without rechecking every HTML item',()=>{
  for(const year of [2026,2027])
   expect(run([],{target:{...target,modelYear:year}})).toMatchObject({
    status:'CARRYOVER_ELIGIBLE',inheritedFromMy:2025,
    mayReuseCanonicalAlias:true,mayApplyProductValue:false
   });
  expect(run([],{target:{...target,modelYear:2025}}).status).toBe('DIRECT_SOURCE_VALID');
 });
 it('blocks carryover when launch monitoring has not reached requested MY',()=>{
  expect(run([],{scope:{...scope,checkedThroughMy:2026}}).status).toBe('MONITORING_GAP');
 });
 it('blocks backwards validity and explicit expiration',()=>{
  expect(run([],{target:{...target,modelYear:2024}}).status).toBe('BEFORE_EFFECTIVE_MY');
  expect(run([],{scope:{...scope,effectiveUntilMy:2026}}).status).toBe('AFTER_SOURCE_EXPIRY');
 });
 it('blocks a generation change or facelift even when the model name stays unchanged',()=>{
  expect(run([{mmvId:mmv,effectiveMy:2026,kind:'NEW_GENERATION',specId:null,status:'CONFIRMED'}]).status)
   .toBe('GENERATION_CHANGE_BLOCKED');
  expect(run([{mmvId:mmv,effectiveMy:2027,kind:'FACELIFT',specId:null,status:'CONFIRMED'}]).status)
   .toBe('FACELIFT_REVALIDATION_REQUIRED');
 });
 it('only supersedes the changed spec, leaving Bluetooth valid when screen is updated',()=>{
  const change:SpecChangeEvent27F={mmvId:mmv,effectiveMy:2027,kind:'SPEC_OVERRIDE',
   specId:208,status:'CONFIRMED'};
  expect(run([change]).status).toBe('SPEC_OVERRIDE_SUPERSEDED');
  expect(run([change],{specId:193}).status).toBe('CARRYOVER_ELIGIBLE');
 });
 it('blocks MY events pending verification and version reconfigurations',()=>{
  expect(run([{mmvId:mmv,effectiveMy:2026,kind:'SPEC_OVERRIDE',
   specId:208,status:'PENDING'}]).status).toBe('UNVERIFIED_CHANGE_PENDING');
  expect(run([{mmvId:mmv,effectiveMy:2026,kind:'VERSION_RECONFIGURATION',
   specId:null,status:'CONFIRMED'}]).status).toBe('VERSION_CHANGE_BLOCKED');
 });
 it('never transports values to a different version, MMV or generation',()=>{
  expect(run([],{target:{...target,mmvId:'different'}}).status).toBe('IDENTITY_MISMATCH');
  expect(run([],{target:{...target,generationKey:'facelift'}}).status).toBe('IDENTITY_MISMATCH');
  expect(run([],{target:{...target,brand:'GWM'}}).status).toBe('IDENTITY_MISMATCH');
 });
 it('requires verified source applicability, not a PDF date or inferred MY',()=>{
  expect(run([],{scope:{...scope,validityStatus:'PENDING'}}).status)
   .toBe('SOURCE_ATTESTATION_REQUIRED');
  expect(run([],{sourceClaimVerified:false}).status).toBe('SOURCE_ATTESTATION_REQUIRED');
  expect(run([],{scope:null}).status).toBe('SOURCE_ATTESTATION_REQUIRED');
 });
 it('keeps provenance evidence, alias and product-value conflict as independent gates',()=>{
  const validity=run();
  const safe={validity,sourceRowQuality:'VERIFIED' as const,
   aliasStatus:'CONFIRMED' as const,modelYearCanonical:true,hasValueConflict:false};
  expect(mayApplyCarriedSpec27F(safe)).toBe(true);
  expect(mayApplyCarriedSpec27F({...safe,sourceRowQuality:'UNVERIFIED'})).toBe(false);
  expect(mayApplyCarriedSpec27F({...safe,aliasStatus:'MISSING'})).toBe(false);
  expect(mayApplyCarriedSpec27F({...safe,hasValueConflict:true})).toBe(false);
 });
});