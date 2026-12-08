import {describe,it,expect} from 'vitest';
import {isOfficialHtmlVehicleMetadataLabel,normalizeOfficialHtmlIdentity,isOfficialHtmlLiteralExcerpt,validateOfficialHtmlSpecClaims,recoverOfficialHtmlNumericExcerpt,decodeOfficialHtmlEntities} from '../src/spec-official-html-extraction';

describe('official HTML spec metadata gate — Leapmotor B10 REEV',()=>{
 it.each([
  'model year','Ano-modelo','Preço','version','versão','commercial version','versão comercial','version label',
  'powertrain type','powertrain classification',
  'tipo de motorização','tipo de propulsão','tipo de trem de força'
 ])('excludes product/MMV identity %s',label=>{
  expect(isOfficialHtmlVehicleMetadataLabel(label)).toBe(true);
 });
 it.each([
  'battery capacity','capacidade da bateria','autonomia elétrica',
  'potência do motor elétrico','airbags','torque'
 ])('preserves technical spec %s',label=>{
  expect(isOfficialHtmlVehicleMetadataLabel(label)).toBe(false);
 });
});

describe('official version identity',()=>{
 it('allows accent and hyphen variants without changing MY',()=>{
  const title=normalizeOfficialHtmlIdentity('Leapmotor B10 Ultra-Híbrido 2027');
  expect(title).toContain(normalizeOfficialHtmlIdentity('Leapmotor B10 Ultra Hibrido 2027'));
  expect(title).not.toContain(normalizeOfficialHtmlIdentity('Leapmotor B10 Ultra-Híbrido 2026'));
  expect(title).not.toContain(normalizeOfficialHtmlIdentity('Leapmotor B10 EV 2027'));
 });
});

describe('official source literal evidence',()=>{
 it('accepts whitespace and nonbreaking-space variations only',()=>{
  const source='Bateria de 18,8\u00a0kWh e motor elétrico de 218 cv';
  expect(isOfficialHtmlLiteralExcerpt(source,'18,8  kWh e motor elétrico')).toBe(true);
  expect(isOfficialHtmlLiteralExcerpt(source,'bateria com 18,8 kWh')).toBe(false);
  expect(isOfficialHtmlLiteralExcerpt(source,'motorização de 220 cv')).toBe(false);
 });
});

describe('official HTML evidence recovery — deterministic contract',()=>{
 const source='Leapmotor B10 Ultra-Híbrido 2027. Bateria 18,8 kWh. Motor de 218 cv. Sete airbags.';
 const claim=(ordinal:number,label:string,sourceExcerpt:string)=>({
  ordinal,label,kind:'numeric' as const,rawValue:'18,8',unit:'kWh',sourceExcerpt
 });
 it('keeps valid evidence when siblings are metadata, duplicated, or paraphrased',()=>{
  const result=validateOfficialHtmlSpecClaims(source,[
   claim(1,'battery capacity','Bateria 18,8 kWh'),
   claim(2,'model year','Leapmotor B10 Ultra-Híbrido 2027'),
   claim(1,'battery capacity','Bateria 18,8 kWh'),
   claim(3,'electric power','Motor com 220 cv'),
   claim(4,'electric power','Motor de 218 cv')
  ]);
  expect(result.claims.map(x=>x.ordinal)).toEqual([1,4]);
  expect(result.rejected.map(x=>x.reason)).toEqual([
   'IDENTITY_METADATA','DUPLICATE_ORDINAL','UNVERIFIED_EXCERPT'
  ]);
 });
 it('does not create evidence from hallucinated values',()=>{
  expect(validateOfficialHtmlSpecClaims(source,[
   claim(1,'electric power','Motor de 250 cv')
  ])).toEqual({claims:[],rejected:[{ordinal:1,reason:'UNVERIFIED_EXCERPT'}]});
 });
 it('does not transform powertrain identity into catalog specs',()=>{
  const result=validateOfficialHtmlSpecClaims(source,[
   claim(1,'powertrain type','Leapmotor B10 Ultra-Híbrido 2027'),
   claim(2,'battery capacity','Bateria 18,8 kWh')
  ]);
  expect(result.claims).toHaveLength(1);
  expect(result.rejected[0]?.reason).toBe('IDENTITY_METADATA');
 });
});

describe('bounded OEM numeric evidence recovery',()=>{
 const source='O B10 Ultra-Híbrido traz motor elétrico traseiro de 218 cv e 240 Nm, associado a bateria de 18,8 kWh.';
 const claim=(value:string,unit:string,sourceExcerpt:string)=>({
  ordinal:1,label:'potência motor elétrico',kind:'numeric' as const,
  rawValue:value,unit,sourceExcerpt
 });
 it('recovers an exact source passage when the model paraphrases the quote',()=>{
  const result=validateOfficialHtmlSpecClaims(source,[
   claim('218','cv','motor elétrico com 218 cv')
  ]);
  expect(result.rejected).toEqual([]);
  expect(result.claims).toHaveLength(1);
  expect(result.claims[0]?.sourceExcerpt).toContain('218 cv');
  expect(result.claims[0]?.evidenceRecovery).toBe('VALUE_ANCHORED_REVIEW_ONLY');
 });
 it('refuses values not in the source',()=>{
  expect(recoverOfficialHtmlNumericExcerpt(source,claim('225','cv','225 cv'))).toBeNull();
 });
 it('refuses ambiguous values repeated in the document',()=>{
  expect(recoverOfficialHtmlNumericExcerpt(source+' Bateria 18,8 kWh.',
   claim('18,8','kWh','bateria 18,8 kWh'))).toBeNull();
 });
 it('does not recover a binary or unsupported unit',()=>{
  const binary={...claim('218','cv','incorrect'),kind:'binary' as const};
  expect(recoverOfficialHtmlNumericExcerpt(source,binary)).toBeNull();
  expect(recoverOfficialHtmlNumericExcerpt(source,claim('218','password','incorrect'))).toBeNull();
 });
});

describe('OEM HTML entity decoding — source/AI parity',()=>{
 it('decodes named and numeric Portuguese entities without modifying measurements',()=>{
  const raw='Ultra-H&iacute;brido &eacute; equipado com um motor el&eacute;trico de 218 cv, bateria de 18,8 kWh e 350 litros. &ccedil; &#231; &#xE7;';
  const decoded=decodeOfficialHtmlEntities(raw);
  expect(decoded).toContain('Ultra-Híbrido é equipado com um motor elétrico');
  expect(decoded).toContain('218 cv, bateria de 18,8 kWh e 350 litros');
  expect(decoded).toContain('ç ç ç');
  expect(isOfficialHtmlLiteralExcerpt(decoded,
   'motor elétrico de 218 cv, bateria de 18,8 kWh')).toBe(true);
 });
 it('does not decode unknown entities or fabricate numeric values',()=>{
  expect(decodeOfficialHtmlEntities('A &untrusted; B &#99999999;')).toBe('A &untrusted; B &#99999999;');
 });
});
