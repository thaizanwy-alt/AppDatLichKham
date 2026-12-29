import { nextCare } from './care.service';
import { permissions } from '../visits/workflow';
describe('care transitions', () => {
  it('does not start a transfer in place of the doctor', () => {
    expect(nextCare('accept', 'DOCTOR', false)).toBeNull();
    expect(nextCare('accept', 'DOCTOR', true)).toBe('PAUSED');
    expect(() => nextCare('resume', 'DOCTOR', true)).toThrow();
    expect(() => nextCare('accept', 'PATIENT', true)).toThrow();
    expect(() => nextCare('offer', null, true)).toThrow();
  });
  it('never issues a result from support', () => {
    expect(() => nextCare('close', 'PAUSED', true)).toThrow();
    expect(nextCare('close', 'SUPPORT', true)).toBe('CLOSED');
    expect(() => nextCare('resume', 'CLOSED', true)).toThrow();
  });
  it('keeps arrived visits actionable past shift end and year boundary', () => {
    const apTime = new Date('2026-12-31T16:45:00+07:00'),
      next = new Date('2027-01-01T00:05:00+07:00');
    const a = {
      apTime,
      confirmCondition: 1,
      shiftEnd: new Date(apTime.getTime() + 900000),
    };
    expect(permissions(a, next).canCheckIn).toBe(false);
    expect(permissions({ ...a, checkedInAt: apTime }, next).canStart).toBe(
      true,
    );
    expect(
      permissions(
        { ...a, checkedInAt: apTime, startedAt: apTime, care: 'PAUSED' },
        next,
      ).canWrite,
    ).toBe(false);
  });
});
