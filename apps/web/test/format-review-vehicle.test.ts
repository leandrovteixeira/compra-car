import { describe, expect, it } from 'vitest';
import { formatReviewVehicle } from '../src/application/admin/format-review-vehicle';

describe('review vehicle title', () => {
  it.each(['LONGITUDE FLEX 2027', 'LONGITUDE FLEX MY2027'])(
    'keeps the year already printed in %s',
    version => expect(formatReviewVehicle('Jeep','Compass',version,'2027')).toBe('Jeep Compass '+version),
  );
  it('appends a missing year and preserves differing source year labels', () => {
    expect(formatReviewVehicle('Jeep','Compass','LONGITUDE FLEX','2027')).toBe('Jeep Compass LONGITUDE FLEX 2027');
    expect(formatReviewVehicle('Jeep','Compass','LONGITUDE FLEX 2026','2027')).toBe('Jeep Compass LONGITUDE FLEX 2026 2027');
  });
});
