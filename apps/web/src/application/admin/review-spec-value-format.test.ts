import {describe,it,expect} from 'vitest';
import {formatReviewSpecValue} from './review-spec-value-format';
describe('compact review queue spec value',()=>{
 it('shows numeric inches as user-readable polegadas',()=>{
  expect(formatReviewSpecValue({kind:'numeric',rawValue:'10',inputUnit:'inch'})).toBe('10 polegadas');
  expect(formatReviewSpecValue({kind:'numeric',rawValue:'1',inputUnit:'inch'})).toBe('1 polegada');
 });
 it('shows PT-BR numeric values and preserves units',()=>{
  expect(formatReviewSpecValue({kind:'numeric',rawValue:'2266',inputUnit:'kg'})).toBe('2.266 kg');
  expect(formatReviewSpecValue({kind:'numeric',rawValue:'10,5',inputUnit:'mm'})).toBe('10,5 mm');
 });
 it('supports scale values but omits values for binary findings',()=>{
  expect(formatReviewSpecValue({kind:'scale',observedValue:'Sport'})).toBe('Sport');
  expect(formatReviewSpecValue({kind:'binary',rawValue:'STANDARD'})).toBeNull();
 });
 it('does not promote missing/unverified values into the list',()=>{
  expect(formatReviewSpecValue({kind:'numeric',rawValue:'UNKNOWN'})).toBeNull();
  expect(formatReviewSpecValue({kind:'numeric',rawValue:null})).toBeNull();
  expect(formatReviewSpecValue(null)).toBeNull();
 });
});