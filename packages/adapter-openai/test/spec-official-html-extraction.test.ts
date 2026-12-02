import {describe,it,expect} from 'vitest';
import {isOfficialHtmlVehicleMetadataLabel} from '../src/spec-official-html-extraction';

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
