import { offline, mockQuery } from '../../test/offline';
import {
  clinicDays,
  clinicSlots,
  openDay,
  registerDay,
  clinicBooking,
  registrationOption,
} from './clinic-policy';
import { ClinicShifts1792886405000 } from './clinic-data-source';
describe('clinic policy with explicit clock, no database', () => {
  it('publishes registration eligibility using the server clock and distinct doctor capacity', () => {
    const now = new Date('2026-11-19T03:00:00Z');
    expect(
      registrationOption('2026-11-19', 'morning', [], 0, now).allowed,
    ).toBe(false);
    expect(
      registrationOption('2026-11-19', 'afternoon', [], 0, now).allowed,
    ).toBe(true);
    expect(registrationOption('2026-11-20', 'all', [], 3, now).allowed).toBe(
      false,
    );
    expect(
      registrationOption('2026-11-20', 'all', [{ type: 'morning' }], 3, now)
        .allowed,
    ).toBe(true);
    expect(registrationOption('2026-11-21', 'all', [], 0, now).allowed).toBe(
      false,
    );
    expect(registrationOption('2026-12-20', 'all', [], 0, now).allowed).toBe(
      false,
    );
  });
  const now = new Date('2026-10-30T17:01:00Z');
  it('uses Vietnam midnight, exactly seven calendar days across month/weekend', () => {
    expect(clinicDays(now)).toEqual([
      '2026-10-31',
      '2026-11-01',
      '2026-11-02',
      '2026-11-03',
      '2026-11-04',
      '2026-11-05',
      '2026-11-06',
    ]);
    expect(() => registerDay('2026-11-07', now)).toThrow();
    expect(() => registerDay('2026-10-30', now)).toThrow();
    expect(registerDay('2026-11-06', now)).toBe('2026-11-06');
  });
  it('opens weekdays only and refuses invalid dates', () => {
    expect(openDay('2026-11-02')).toBe(true);
    expect(openDay('2026-10-31')).toBe(false);
    expect(openDay('2026-02-30')).toBe(false);
    expect(() => registerDay('2026-11-01', now)).toThrow();
  });
  it('never produces a slot crossing lunch; accepts final quarters', () => {
    const slots = clinicSlots();
    expect(slots).toHaveLength(32);
    expect(slots[0]).toBe('08:00');
    expect(slots).toContain('11:45');
    expect(slots).not.toContain('12:00');
    expect(slots.at(-1)).toBe('16:45');
    for (const t of ['07:45', '12:00', '12:45', '17:00'])
      expect(() => clinicBooking('2026-11-02 ' + t, now)).toThrow();
    expect(() => clinicBooking('2026-11-02 11:45', now)).not.toThrow();
  });
  it('migration refuses duplicate column before DDL', async () => {
    const query = jest.fn();
    await expect(
      new ClinicShifts1792886405000().up(
        Object.assign(offline().createQueryRunner(), {
          hasTable: () => Promise.resolve(true),
          hasColumn: () => Promise.resolve(true),
          query,
        }),
      ),
    ).rejects.toThrow();
    expect(query).not.toHaveBeenCalled();
  });
  it('rollback refuses managed history without executing DROP', async () => {
    const query = mockQuery().mockResolvedValue([{ id: 1 }]);
    await expect(
      new ClinicShifts1792886405000().down(
        Object.assign(offline().createQueryRunner(), { query }),
      ),
    ).rejects.toThrow();
    expect(query).toHaveBeenCalledTimes(1);
    expect(query.mock.calls[0][0]).toContain('SELECT');
  });
});
