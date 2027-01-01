/** Unknown coverage must remain distinct from an explicitly absent feature. */
export function binarySpecOption(value: boolean | null): string {
  return value === null ? 'unknown' : value ? 'available' : 'not_available';
}
export function binarySpecValue(value: string): boolean | null {
  if (value === 'unknown') return null;
  if (value === 'available') return true;
  if (value === 'not_available') return false;
  throw Error('INVALID_BINARY_SPEC_OPTION');
}
