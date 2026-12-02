import {describe,expect,it} from 'vitest';
import {evaluateBrandSourceCoverage,BRAND_SOURCE_CAPABILITIES} from '../src/agents';
import type {BrandConnectorResearch,ConnectorSourceEntry} from '../src/agents';

const make=(entries:ConnectorSourceEntry[],modelVerified=0,configVerified=0):
 Pick<BrandConnectorResearch,'sourceEntries'|'sourceCrawlTelemetry'>=>({
 sourceEntries:entries,sourceCrawlTelemetry:{
 indexPagesChecked:1,productLinksFound:modelVerified,productPagesVerified:modelVerified,
 addedProductPages:0,productPagesWithBrlAmount:0,productPagesWithPriceTermsOnly:0,
 failedProductPages:[],httpRequests:4,httpFailedRequests:0,httpRedirects:0,
 htmlBytesDownloaded:4000,elapsedMs:100,indexPhaseMs:20,productPhaseMs:80,
 configuratorsDiscovered:configVerified,configuratorsHttpVerified:configVerified,
 configuratorsVariantVerified:0,
 }});
const entry=(type:ConnectorSourceEntry['type'],url:string,notes?:string):
 ConnectorSourceEntry=>({type,url,priority:1,notes});
describe('Brand source capability coverage — shared GWM / Ford / Leapmotor regressions',()=>{
 it('has a stable checklist of six distinct downstream capabilities',()=>{
  expect(BRAND_SOURCE_CAPABILITIES).toEqual([
   'MODEL_IDENTITY','VERSION_EQUIPMENT','TECHNICAL_DATA',
   'COMMERCIAL_PRICE','MODEL_YEAR','OFFICIAL_NEWS',
  ]);
 });
 it('Leapmotor: HTTP-verified configurator is not REEV equipment coverage',()=>{
  const root='https://www.leapmotor.com.br';
  const result=evaluateBrandSourceCoverage(make([
   entry('MODEL_INDEX',root+'/'),
   entry('MODEL_PAGE',root+'/b10.html'),
   entry('CONFIGURATOR',root+'/b10/monte.html',
    'HTTP_VERIFIED; VERSION_SELECTION_UNVERIFIED'),
   entry('MEDIA_CENTER','https://www.media.stellantis.com/br-pt/leapmotor'),
   entry('PRICE_LIST',root+'/condicoes-especiais.html'),
  ],1,1));
  expect(result.capabilityStatuses.find(x=>x.capability==='MODEL_IDENTITY')?.state)
    .toBe('HTTP_VERIFIED');
  expect(result.capabilityStatuses.find(x=>x.capability==='VERSION_EQUIPMENT'))
    .toMatchObject({state:'HTTP_VERIFIED',blocker:'VARIANT_EQUIPMENT_NOT_VERIFIED'});
  expect(result.capabilityStatuses.find(x=>x.capability==='TECHNICAL_DATA')?.state)
    .toBe('DISCOVERED');
  expect(result.variantVerifiedCapabilities).toBe(0);
  expect(result.completeness).toBe('PARTIAL');
 });
 it('Ford: a PDF URL and price page are discovered but not automatically parsed',()=>{
  const result=evaluateBrandSourceCoverage(make([
   entry('MODEL_PAGE','https://www.ford.com.br/picapes/ranger/'),
   entry('TECHNICAL_SHEET','https://www.ford.com.br/content/dam/ford/pdf/ranger-xls.pdf'),
   entry('PRICE_LIST','https://www.ford.com.br/compre/'),
  ],1));
  expect(result.capabilityStatuses.find(x=>x.capability==='TECHNICAL_DATA'))
    .toMatchObject({state:'DISCOVERED',blocker:'TECHNICAL_VALUES_NOT_VALIDATED'});
  expect(result.capabilityStatuses.find(x=>x.capability==='VERSION_EQUIPMENT')?.state)
    .toBe('DISCOVERED');
 });
 it('GWM: a media center alone does not certify product specifications',()=>{
  const result=evaluateBrandSourceCoverage(make([
   entry('MODEL_INDEX','https://www.gwmmotors.com.br/pt/modelos'),
   entry('MEDIA_CENTER','https://www.gwmmotors.com.br/pt/media-center'),
  ]));
  expect(result.missingCapabilities).toContain('COMMERCIAL_PRICE');
  expect(result.capabilityStatuses.find(x=>x.capability==='MODEL_IDENTITY')?.state)
    .toBe('DISCOVERED');
  expect(result.capabilityStatuses.find(x=>x.capability==='MODEL_YEAR')?.state)
    .toBe('DISCOVERED');
  expect(result.verifiedCapabilities).toBe(0);
 });
 it('no mapped URL is never silently considered complete',()=>{
  const result=evaluateBrandSourceCoverage(make([]));
  expect(result.missingCapabilities).toEqual([...BRAND_SOURCE_CAPABILITIES]);
  expect(result.verifiedCapabilities).toBe(0);
  expect(result.completeness).toBe('PARTIAL');
 });
});
