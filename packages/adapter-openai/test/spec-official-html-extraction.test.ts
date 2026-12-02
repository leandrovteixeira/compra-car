import {describe,it,expect} from 'vitest';
import {isOfficialHtmlVehicleMetadataLabel,normalizeOfficialHtmlIdentity} from '../src/spec-official-html-extraction';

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
