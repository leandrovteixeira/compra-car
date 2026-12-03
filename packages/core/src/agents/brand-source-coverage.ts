import type {BrandConnectorResearch,ConnectorSourceEntry} from './brand-connector-types';

/** One reusable source coverage contract; no discovery confidence is a readiness signal. */
export const BRAND_SOURCE_CAPABILITIES=[
  'MODEL_IDENTITY','VERSION_EQUIPMENT','TECHNICAL_DATA',
  'COMMERCIAL_PRICE','MODEL_YEAR','OFFICIAL_NEWS',
] as const;
export type BrandSourceCapability=typeof BRAND_SOURCE_CAPABILITIES[number];
export type SourceCoverageState='MISSING'|'DISCOVERED'|'HTTP_VERIFIED'|'VARIANT_VERIFIED';
export interface BrandSourceCapabilityStatus {
  readonly capability:BrandSourceCapability;
  readonly state:SourceCoverageState;
  readonly sourceUrls:readonly string[];
  readonly blocker:string|null;
}
export interface BrandSourceCoverage {
  readonly completeness:'COMPLETE'|'PARTIAL';
  readonly capabilityStatuses:readonly BrandSourceCapabilityStatus[];
  readonly discoveredCapabilities:number;
  readonly verifiedCapabilities:number;
  readonly variantVerifiedCapabilities:number;
  readonly missingCapabilities:readonly BrandSourceCapability[];
  readonly unresolvedCapabilities:readonly BrandSourceCapability[];
}
const sourceTypes:Record<BrandSourceCapability,readonly ConnectorSourceEntry['type'][]>={
  MODEL_IDENTITY:['MODEL_INDEX','MODEL_PAGE'],
  VERSION_EQUIPMENT:['CONFIGURATOR','TECHNICAL_SHEET','MODEL_PAGE'],
  TECHNICAL_DATA:['TECHNICAL_SHEET','MODEL_PAGE','MEDIA_CENTER'],
  COMMERCIAL_PRICE:['PRICE_LIST','CONFIGURATOR','MODEL_PAGE'],
  MODEL_YEAR:['MODEL_PAGE','TECHNICAL_SHEET','MEDIA_CENTER'],
  OFFICIAL_NEWS:['MEDIA_CENTER'],
};
const stateRank:Record<SourceCoverageState,number>={
 MISSING:0,DISCOVERED:1,HTTP_VERIFIED:2,VARIANT_VERIFIED:3,
};
/**
 * Technical-sheet/media/news URLs are only *discovered* without their own
 * HTTP/identity checks. A successful landing-page request is never proof
 * of its specific vehicle, MY or equipment.
 */
export function evaluateBrandSourceCoverage(
 research:Pick<BrandConnectorResearch,'sourceEntries'|'sourceCrawlTelemetry'>,
):BrandSourceCoverage{
 const entries=research.sourceEntries;
 const telemetry=research.sourceCrawlTelemetry;
 const status:BrandSourceCapabilityStatus[]=BRAND_SOURCE_CAPABILITIES.map(capability=>{
  const matching=entries.filter(entry=>sourceTypes[capability].includes(entry.type));
  let state:SourceCoverageState=matching.length?'DISCOVERED':'MISSING';
  const modelVerified=(telemetry?.productPagesVerified??0)>0&&
    matching.some(x=>x.type==='MODEL_PAGE');
  const configuratorVerified=(telemetry?.configuratorsHttpVerified??0)>0&&
    matching.some(x=>x.type==='CONFIGURATOR'&&
      (x.notes??'').includes('HTTP_VERIFIED'));
  // Only a separate attested variant-specific content capture can promote
  // equipment from HTTP_VERIFIED to VARIANT_VERIFIED. Count alone is not proof.
  if(capability==='MODEL_IDENTITY'&&modelVerified)state='HTTP_VERIFIED';
  if(capability==='VERSION_EQUIPMENT'&&configuratorVerified)state='HTTP_VERIFIED';
  if(capability==='COMMERCIAL_PRICE'&&configuratorVerified)state='HTTP_VERIFIED';
  const blocker: string|null=state==='MISSING'?'SOURCE_NOT_DISCOVERED':
   capability==='VERSION_EQUIPMENT'?'VARIANT_EQUIPMENT_NOT_VERIFIED':
   capability==='MODEL_YEAR'?'MODEL_YEAR_NOT_VERIFIED':
   capability==='COMMERCIAL_PRICE'?'PRICE_NOT_VALIDATED':
   capability==='TECHNICAL_DATA'?'TECHNICAL_VALUES_NOT_VALIDATED':
   capability==='OFFICIAL_NEWS'?'NEWS_SOURCE_CONTENT_NOT_VERIFIED':
   state==='DISCOVERED'?'MODEL_IDENTITY_NOT_VERIFIED':null;
  return {capability,state,sourceUrls:[...new Set(matching.map(x=>x.url))].sort(),blocker};
 });
 return {
  completeness:status.every(x=>stateRank[x.state]>=2)?'COMPLETE':'PARTIAL',
  capabilityStatuses:status,
  discoveredCapabilities:status.filter(x=>x.state!=='MISSING').length,
  verifiedCapabilities:status.filter(x=>stateRank[x.state]>=2).length,
  variantVerifiedCapabilities:status.filter(x=>x.state==='VARIANT_VERIFIED').length,
  missingCapabilities:status.filter(x=>x.state==='MISSING').map(x=>x.capability),
  unresolvedCapabilities:status.filter(x=>x.blocker!==null).map(x=>x.capability),
 };
}
