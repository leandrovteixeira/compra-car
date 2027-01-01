import { expect, it } from 'vitest';
import { flightAdmissionReason } from './flight-admission-reason';

it('shows the audited reason and keeps unknown codes visible', () => {
  expect(flightAdmissionReason('DAY_LIMIT')).toContain('diário global');
  expect(flightAdmissionReason('NO_NEW_EVIDENCE')).toContain('NO_NEW_EVIDENCE');
  expect(flightAdmissionReason('SLOT_BUSY')).toContain('vaga');
  expect(flightAdmissionReason('FUTURE_CODE')).toBe('FUTURE_CODE');
});
