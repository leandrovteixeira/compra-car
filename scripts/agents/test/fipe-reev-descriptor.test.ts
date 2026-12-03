import {describe,it,expect} from 'vitest';
import {fipeRangeExtenderDescriptorMatch,fipeVersionEvidence} from '../fipe-agent-pilot';
const base={targetModel:'B10',commercialPowertrain:'Ultra-Híbrido REEV',
 fipeLabel:'B10 1.5 16V',fipeFuel:'Híbrido',fipeModelYear:2027,
 validatedModelYears:[2027]};
describe('FIPE manufacturer REEV engine-only display name',()=>{
 it('recognizes the 2027 B10 REEV despite FIPE calling it 1.5 16V',()=>{
  expect(fipeVersionEvidence('Ultra-Híbrido','B10 1.5 16V').partial).toBe(false);
  expect(fipeRangeExtenderDescriptorMatch(base)).toBe(true);
 });
 it('rejects BEV, different model, wrong fuel and missing manufacturer MY',()=>{
  expect(fipeRangeExtenderDescriptorMatch({...base,commercialPowertrain:'Elétrico BEV'})).toBe(false);
  expect(fipeRangeExtenderDescriptorMatch({...base,fipeFuel:'Elétrico'})).toBe(false);
  expect(fipeRangeExtenderDescriptorMatch({...base,fipeLabel:'C10 1.5 16V'})).toBe(false);
  expect(fipeRangeExtenderDescriptorMatch({...base,validatedModelYears:[2026]})).toBe(false);
  expect(fipeRangeExtenderDescriptorMatch({...base,fipeLabel:'B10 EV'})).toBe(false);
 });
});