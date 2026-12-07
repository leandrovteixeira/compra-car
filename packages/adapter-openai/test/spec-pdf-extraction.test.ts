import {describe,it,expect} from 'vitest';
import type {Response} from 'openai/resources/responses/responses';
import {extractManufacturerPdfClaims27} from '../src/spec-pdf-extraction';
const source={brand:'Ford',model:'Ranger',version:'Limited',modelYear:2027,
 sourceUrl:'https://media.ford.com/content/dam/ranger-limited-my27.pdf',
 bytes:Buffer.from('%PDF'+'.'.repeat(600))};
const response=(year='Ranger MY 2027')=>({
 status:'completed',model:'gpt-5.4-mini-2026-03-17',
 usage:{input_tokens:5000,output_tokens:250,input_tokens_details:{cached_tokens:0}},
 output_text:JSON.stringify({modelYearEvidence:year,versionEvidence:'Ranger Limited',
  claims:[{ordinal:1,page:2,label:'Trava da tampa da caçamba',kind:'binary',
    rawValue:'S',unit:null,sourceExcerpt:'Trava da tampa da caçamba - Limited S'}]})
}) as unknown as Response;
describe('manufacturer PDF supervised adapter',()=>{
 it('extracts only model-year and version-bound claims with usage telemetry',async()=>{
  const events:unknown[]=[];
  const r=await extractManufacturerPdfClaims27({source,apiKey:'test',
   transport:async()=>response(),onUsage:x=>{events.push(x)}});
  expect(r.claims).toHaveLength(1);
  expect(r.documentSha256).toMatch(/^[a-f0-9]{64}$/u);
  expect(r.estimatedCostUsd).toBeGreaterThan(0);
  expect(events).toHaveLength(1);
 });
 it('keeps original 8-inch cluster evidence but strips the measurement from the spec concept',async()=>{
   const mock={...response(),output_text:JSON.stringify({
     modelYearEvidence:'Ranger MY 2027',versionEvidence:'Ranger Limited',
     claims:[{ordinal:1,page:2,label:'Painel de instrumentos colorido de 8’’',
       kind:'numeric',rawValue:'8',unit:'inch',
       sourceExcerpt:'Painel de instrumentos colorido de 8’’ — Limited 8’’'}]
   })} as unknown as Response;
   const result=await extractManufacturerPdfClaims27({
     source,apiKey:'test',transport:async()=>mock
   });
   expect(result.claims[0]).toMatchObject({
     label:'Painel de instrumentos colorido',rawLabel:'Painel de instrumentos colorido de 8’’',
     rawValue:'8',unit:'inch'
   });
 });
 it('rejects an unproven model year',async()=>{
  await expect(extractManufacturerPdfClaims27({source,apiKey:'test',
   transport:async()=>response('Ranger MY 2025')}))
   .rejects.toThrow('SPEC_PDF_MY_VERSION_UNVERIFIED');
 });
 it('does not fetch untrusted source or accept corrupt PDFs',async()=>{
  await expect(extractManufacturerPdfClaims27({source:{
    ...source,sourceUrl:'https://example.com/fake.pdf'},apiKey:'test',
    transport:async()=>response()})).rejects.toThrow('SPEC_PDF_SOURCE_INVALID');
  await expect(extractManufacturerPdfClaims27({source:{
    ...source,bytes:Buffer.from('not-a-pdf')},apiKey:'test',
    transport:async()=>response()})).rejects.toThrow('SPEC_PDF_FILE_INVALID');
 });
 it('does not execute when admission cap is too low',async()=>{
  await expect(extractManufacturerPdfClaims27({source,apiKey:'test',maxCostUsd:0.01,
    transport:async()=>{throw Error('unexpected provider request')}}))
    .rejects.toThrow('SPEC_PDF_BUDGET_PRECHECK_FAILED');
 });
 it('allows operator-provided Leapmotor REEV MY26 PDF as MY2027 review candidate, not automatic proof',async()=>{
  const operator={...source,brand:'Leapmotor',model:'B10',
   version:'Ultra-Híbrido',modelYear:2027,
   sourceUrl:'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/import-engine-documents/agent-spec-inbox/1237/catalog.pdf',
   operatorUploaded:true};
  const mock={...response(),output_text:JSON.stringify({
   modelYearEvidence:'2026',versionEvidence:'Leapmotor B10 Ultra-Híbrido',
   claims:[{ordinal:1,page:3,label:'Capacidade da bateria 18,8 kWh',
    kind:'numeric',rawValue:'18,8',unit:'kWh',
    sourceExcerpt:'Bateria LFP 18,8 kWh'}]
  })} as unknown as Response;
  const result=await extractManufacturerPdfClaims27({
   source:operator,apiKey:'test',transport:async()=>mock,
  });
  expect(result.modelYear).toBe(2027);
  expect(result.declaredYearEvidence).toBe('2026');
  expect(result.claims).toHaveLength(1);
 });
 it.each([
  ['Jeep Compass Sport Flex', 'Dados técnicos modelo 2027', true],
  ['Jeep Compass Sport Flex', 'Dados técnicos modelo 2026', false],
  ['Jeep Compass Longitude Flex', 'Dados técnicos modelo 2027', false],
 ])('checks a dated commercial label against separate PDF evidence (%s, %s)',async(version,year,valid)=>{
  const mock={...response(),output_text:JSON.stringify({
   modelYearEvidence:year,versionEvidence:version,
   claims:[{ordinal:1,page:1,label:'Torque máximo',kind:'numeric',
     rawValue:'270',unit:'Nm',sourceExcerpt:'Torque máximo 270 Nm'}]
  })} as unknown as Response;
  const extraction=extractManufacturerPdfClaims27({
   source:{...source,brand:'Jeep',model:'Compass',version:'SPORT FLEX 2027',operatorUploaded:true},
   apiKey:'test',transport:async()=>mock
  });
  if(valid) await expect(extraction).resolves.toMatchObject({declaredYearEvidence:year,declaredVersionEvidence:version});
  else await expect(extraction).rejects.toThrow('SPEC_PDF_MY_VERSION_UNVERIFIED');
 });
 it('does not accept a different commercial version in uploaded PDF',async()=>{
  const operator={...source,brand:'Leapmotor',model:'B10',
   version:'Ultra-Híbrido',modelYear:2027,
   operatorUploaded:true};
  const mock={...response(),output_text:JSON.stringify({
   modelYearEvidence:'2026',versionEvidence:'B10 Elétrico',
   claims:[{ordinal:1,page:1,label:'Bateria',kind:'numeric',
    rawValue:'67',unit:'kWh',sourceExcerpt:'Bateria 67 kWh'}]
  })} as unknown as Response;
  await expect(extractManufacturerPdfClaims27({
   source:operator,apiKey:'test',transport:async()=>mock,
  })).rejects.toThrow('SPEC_PDF_MY_VERSION_UNVERIFIED');
 });

});
