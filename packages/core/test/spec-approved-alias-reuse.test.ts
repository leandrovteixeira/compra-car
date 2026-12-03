import {describe,it,expect} from 'vitest';
import {planApprovedSpecAliasReuse27,type ReusableSpecValue27,type ApprovedScopedSpecAlias27} from '../src/agents/spec-approved-alias-reuse';
const hashes=['a'.repeat(64),'b'.repeat(64)] as const;
const pdf=(productId:number,rawValue:string|null,kind:'binary'|'numeric'='numeric'):ReusableSpecValue27=>({
 productId,modelYear:2027,brand:'Ford',version:productId===1236?'XLS V6':'Limited V6',
 rawLabel:kind==='numeric'?'Tela central multifuncional touch screen HD':'Bluetooth',
 kind,rawValue,unit:kind==='numeric'?'inch':null,availability:'STANDARD',
 sourceQuality:'CORROBORATED',pdfSha256:hashes[0],htmlSha256:hashes[1],
 sourceIdentityVerified:true,sourceOrdinal:19
});
const aliases:ApprovedScopedSpecAlias27[]=[
 {id:'1',label:'Tela central multifuncional touch screen HD',locale:'pt-BR',
  categoryKey:'Display Screen size',contextKey:'FORD',kind:'numeric',
  status:'CONFIRMED',targetSpecId:208,decisionId:'approved-1'},
 {id:'2',label:'Bluetooth',locale:'pt-BR',categoryKey:'Bluetooth',contextKey:'FORD',
  kind:'binary',status:'CONFIRMED',targetSpecId:193,decisionId:'approved-2'}
];
const catalog=[
 {id:208,kind:'numeric' as const,unit:'inch',active:true,categoryKey:'Display Screen size',label:'Central multimídia com tela de 10 polegadas',displayUnit:'pol',displayMultiplier:1},
 {id:193,kind:'binary' as const,unit:null,active:true,categoryKey:'Bluetooth',label:'Bluetooth para dispositivos',displayUnit:null,displayMultiplier:1}
];
const run=(observations:ReusableSpecValue27[],override:Partial<Parameters<typeof planApprovedSpecAliasReuse27>[0]>={})=>
 planApprovedSpecAliasReuse27({observations,aliases,canonicalSpecs:catalog,
 existingSelections:[],locale:'pt-BR',brand:'Ford',...override});
describe('S27E approved alias reuse across vehicles',()=>{
 it('reuses alias but keeps a unique numeric value for each version',()=>{
  expect(run([pdf(1236,'10'),pdf(1237,'12')]).map(r=>({
   productId:r.productId,value:r.value,specId:r.specId,decision:r.decision
  }))).toEqual([
   {productId:1236,value:10,specId:208,decision:'AUTO_APPLY_ELIGIBLE'},
   {productId:1237,value:12,specId:208,decision:'AUTO_APPLY_ELIGIBLE'}
  ]);
 });
 it('recognizes already applied product without duplicate application',()=>{
  expect(run([pdf(1236,'10')],{existingSelections:[{
   productId:1236,modelYear:2027,specId:208
  }]} )[0]).toMatchObject({
   decision:'SKIP_ALREADY_APPLIED',reason:'ALREADY_HAS_SELECTED_VALUE'
  });
 });
 it('supports trusted binary values without copying them across versions',()=>{
  const values=run([
   pdf(1236,null,'binary'),
   {...pdf(1237,null,'binary'),availability:'NOT_AVAILABLE'}
  ]);
  expect(values.map(v=>v.isPresent)).toEqual([true,false]);
 });
 it('never accepts ambiguous PDFs, incomplete identity, or optional equipment',()=>{
  expect(run([{...pdf(1237,'12'),sourceQuality:'SOURCE_AMBIGUOUS'}])[0].reason)
   .toBe('SOURCE_QUALITY_UNVERIFIED');
  expect(run([{...pdf(1237,'12'),sourceIdentityVerified:false}])[0].reason)
   .toBe('MODEL_VERSION_YEAR_NOT_VERIFIED');
  expect(run([{...pdf(1237,'12'),availability:'OPTIONAL'}])[0].reason)
   .toBe('AVAILABILITY_UNRESOLVED');
 });
 it('keeps other brands, units, scales and conflicting aliases in review',()=>{
  expect(run([pdf(1237,'12')],{brand:'GWM'})[0].decision).toBe('REVIEW_REQUIRED');
  expect(run([{...pdf(1237,'12'),unit:'mm'}])[0].reason)
   .toBe('NUMERIC_VALUE_OR_UNIT_MISMATCH');
  expect(run([pdf(1237,'12')],{aliases:[...aliases,{
   ...aliases[0]!,targetSpecId:193,id:'3'
  }]} )[0].reason).toBe('CONFLICTING_APPROVED_ALIASES');
  expect(run([pdf(1237,'12')],{canonicalSpecs:[{
   ...catalog[0]!,kind:'scale'
  },catalog[1]!]} )[0].decision).toBe('REVIEW_REQUIRED');
 });
 it('accepts 600 Nm stored as Nm with verified kgfm presentation factor',()=>{
  const torqueAlias={...aliases[0]!,id:'t',label:'Torque',categoryKey:'Max torque',
   targetSpecId:25};
  const torqueSpec={id:25,kind:'numeric' as const,unit:'Nm',
   active:true,categoryKey:'Max torque',label:'Torque máximo (kgfm)',
   displayUnit:'kgfm',displayMultiplier:0.101971621297793};
  const observed={...pdf(1237,'600'),rawLabel:'Torque',unit:'Nm'};
  expect(run([observed],{aliases:[torqueAlias],canonicalSpecs:[torqueSpec]})[0])
   .toMatchObject({decision:'AUTO_APPLY_ELIGIBLE',specId:25,value:600});
  expect(run([observed],{aliases:[torqueAlias],canonicalSpecs:[
   {...torqueSpec,displayMultiplier:1}
  ]})[0].reason).toBe('CANONICAL_DISPLAY_UNIT_CONFLICT');
  expect(run([observed],{aliases:[torqueAlias],canonicalSpecs:[
   {...torqueSpec,displayUnit:'Nm'}
  ]})[0].reason).toBe('CANONICAL_DISPLAY_UNIT_CONFLICT');
 });
 it('rejects unapproved or cross-category aliases',()=>{
  expect(run([pdf(1237,'12')],{aliases:[{...aliases[0]!,status:'REVOKED'}]})[0].reason)
   .toBe('NO_APPROVED_SCOPED_ALIAS');
  expect(run([pdf(1237,'12')],{aliases:[{...aliases[0]!,categoryKey:'Other'}]})[0].reason)
   .toBe('CANONICAL_SCOPE_OR_TYPE_MISMATCH');
 });
});
