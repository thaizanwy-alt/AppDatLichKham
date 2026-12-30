import { permissions, policy, transition, Timing, Action } from './workflow';

const at = new Date('2026-12-31T08:00:00+07:00');
const clock = (minutes: number) => new Date(at.getTime() + minutes * 60000);
const confirmed: Timing = {
  apTime: at,
  confirmCondition: 1,
  shiftEnd: clock(240),
};
const arrived = { ...confirmed, checkedInAt: clock(-30) };
const started = { ...arrived, startedAt: at };
describe('workflow 4A', () => {
  it.each([-31, -30, 0, 17, 239, 240, 1440])('intake minute %s', (m) => {
    expect(permissions(confirmed, clock(m)).canCheckIn).toBe(
      m >= -30 && m < 240,
    );
  });
  it.each([14, 15, 19, 959, 960])('manual no-show minute %s', (m) => {
    expect(permissions(confirmed, clock(m)).canMiss).toBe(m >= 15 && m < 960);
  });
  it.each([61, 60, 59, 1, 0, -1])('self service minutes left %s', (m) => {
    for (const status of [0, 1, 4, 2, -1, -2, 3]) {
      const p = permissions(
        { ...confirmed, confirmCondition: status },
        clock(-m),
      );
      const expected = status === 0 ? m > 0 : [1, 4].includes(status) && m > 60;
      expect([p.canCancel, p.canReschedule]).toEqual([expected, expected]);
    }
  });
  it('uses separate cutoffs, validates config', () => {
    const rules = policy({
      PATIENT_CANCEL_CUTOFF_MINUTES: '30',
      PATIENT_RESCHEDULE_CUTOFF_MINUTES: '40',
    });
    expect(permissions(confirmed, clock(-40), rules)).toMatchObject({
      canCancel: true,
      canReschedule: false,
    });
    for (const raw of ['-1', 'invalid', '30.5', '1441', ''])
      expect(() => policy({ CHECK_IN_EARLY_MINUTES: raw })).toThrow();
  });
  it('rejects missing shift, past day, next year and missing legacy milestones', () => {
    expect(permissions({ ...confirmed, shiftEnd: null }, at).canCheckIn).toBe(
      false,
    );
    expect(permissions(confirmed, clock(-1440)).canCheckIn).toBe(false);
    expect(permissions(confirmed, clock(960)).sameDay).toBe(false);
    expect(
      permissions({ ...confirmed, hasEncounter: true }, clock(20)).canMiss,
    ).toBe(false);
  });
  it('legal transitions including interrupted exam', () => {
    expect(transition(confirmed, 'CHECKED_IN', clock(-30))).toBe(1);
    expect(transition(arrived, 'STARTED', at)).toBe(1);
    expect(transition(started, 'DRAFT', at)).toBe(1);
    expect(transition(started, 'RESULT_AVAILABLE', clock(1000))).toBe(2);
    expect(transition(confirmed, 'MISSED', clock(15))).toBe(3);
    expect(transition(confirmed, 'CLINIC_CANCEL', clock(-120))).toBe(-2);
    expect(
      transition({ ...confirmed, confirmCondition: 4 }, 'CLINIC_CANCEL', at),
    ).toBe(-2);
  });
  it('canDoctorCancel only allows confirmed visits before check-in without encounter or transfer', () => {
    expect(permissions(confirmed, clock(-120)).canDoctorCancel).toBe(true);
    expect(
      permissions({ ...confirmed, confirmCondition: 4 }, at).canDoctorCancel,
    ).toBe(true);
    for (const blocked of [
      { ...confirmed, confirmCondition: 0 },
      arrived,
      started,
      { ...confirmed, confirmCondition: 2 },
      { ...confirmed, confirmCondition: 3 },
      { ...confirmed, confirmCondition: -1 },
      { ...confirmed, confirmCondition: -2 },
      { ...confirmed, hasEncounter: true },
      { ...confirmed, care: 'PAUSED' },
      { ...confirmed, coordination: 9 },
    ]) {
      expect(permissions(blocked, at).canDoctorCancel).toBe(false);
    }
  });
  const invalid: [Timing, Action, number][] = [
    [confirmed, 'STARTED', 0],
    [arrived, 'STARTED', -1],
    [started, 'STARTED', 0],
    [arrived, 'CHECKED_IN', 0],
    [started, 'CHECKED_IN', 0],
    [confirmed, 'DRAFT', 0],
    [arrived, 'DRAFT', 0],
    [confirmed, 'RESULT_AVAILABLE', 0],
    [started, 'RESULT_AVAILABLE', -1],
    [arrived, 'RESULT_AVAILABLE', 0],
    [arrived, 'MISSED', 20],
    [started, 'MISSED', 20],
    [confirmed, 'MISSED', 14],
    [{ ...confirmed, confirmCondition: 0 }, 'CLINIC_CANCEL', 0],
    [arrived, 'CLINIC_CANCEL', 0],
    [started, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, hasEncounter: true }, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, care: 'REQUEST' }, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, coordination: 12 }, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, confirmCondition: 2 }, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, confirmCondition: -2 }, 'CLINIC_CANCEL', 0],
    [{ ...confirmed, confirmCondition: 3 }, 'CHECKED_IN', 15],
    [{ ...started, confirmCondition: 2 }, 'DRAFT', 0],
    [{ ...started, confirmCondition: 3 }, 'RESULT_AVAILABLE', 30],
  ];
  it.each(invalid)('invalid %# %j %s at %d', (row, action, m) => {
    expect(() => transition(row, action, clock(m))).toThrow();
  });
});
