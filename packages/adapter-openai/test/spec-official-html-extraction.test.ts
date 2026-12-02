import {describe,it,expect} from 'vitest';
import {isOfficialHtmlVehicleMetadataLabel,normalizeOfficialHtmlIdentity,isOfficialHtmlLiteralExcerpt} from '../src/spec-official-html-extraction';

describe('official HTML spec metadata gate — Leapmotor B10 REEV',()=>{
 it.each([
  'model year','Ano-modelo','Preço','version','versão',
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
