import { describe, expect, it } from 'vitest';
import {
  binarySpecOption,
  binarySpecValue,
} from '../src/application/admin/administrative-spec-binary';
describe('binary Spec coverage UI round trip', () => {
  it.each([null, true, false])('preserves %s without converting unknown to absent', (value) => {
    expect(binarySpecValue(binarySpecOption(value))).toBe(value);
  });
  it('rejects disabled or invented states instead of saving absence', () => {
    expect(() => binarySpecValue('optional')).toThrow('INVALID_BINARY_SPEC_OPTION');
    expect(() => binarySpecValue('invented')).toThrow('INVALID_BINARY_SPEC_OPTION');
  });
});
