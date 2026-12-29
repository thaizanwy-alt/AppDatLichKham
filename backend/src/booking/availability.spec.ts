import { offline } from '../../test/offline';
import { BookingService } from './booking.service';
import { bookingDay } from './booking.rules';

describe('day availability without database', () => {
  it.each([
    '2027-02-30',
    '2026-13-01',
    '2026-1-01',
    '1999-01-01',
    '2101-01-01',
  ])('rejects invalid date %s before querying', async (value) => {
    const db = { query: jest.fn() };
    await expect(
      new BookingService(Object.assign(offline(), db)).dayAvailability(
        1,
        value,
      ),
    ).rejects.toThrow();
    expect(db.query).not.toHaveBeenCalled();
  });
  it('accepts leap day and represents privacy-safe statuses, with past taking priority', async () => {
    jest.useFakeTimers().setSystemTime(Date.parse('2026-10-27T00:00:00Z'));
    expect(bookingDay('2028-02-29')).toBe('2028-02-29');
    const db = {
      query: jest.fn().mockResolvedValue([
        {
          id: 5,
          name: 'Synthetic',
          specialty: 'General',
          active: true,
          time: '08:00',
          scheduled: true,
          occupied: false,
        },
        {
          id: 5,
          name: 'Synthetic',
          specialty: 'General',
          active: true,
          time: '08:15',
          scheduled: true,
          occupied: true,
        },
        {
          id: 5,
          name: 'Synthetic',
          specialty: 'General',
          active: true,
          time: '08:30',
          scheduled: false,
          occupied: false,
        },
      ]),
    };
    const service = new BookingService(Object.assign(offline(), db));
    const result = await service.dayAvailability(1, '2026-10-28');
    expect(result.doctors[0].slots.map((s) => s.status)).toEqual([
      'free',
      'booked',
      'no_shift',
    ]);
    expect(Object.keys(result.doctors[0])).toEqual([
      'id',
      'name',
      'specialty',
      'active',
      'slots',
    ]);
    const past = await service.dayAvailability(1, '2020-01-01');
    expect(past.doctors[0].slots.every((s) => s.status === 'past')).toBe(true);
    jest.useRealTimers();
  });
  it('refuses exclusion owned by another Patient before availability is read', async () => {
    const query = jest
      .fn()
      .mockResolvedValue([{ patientId: 9, wallTime: '2099-01-01T07:00:00' }]);
    const db = { manager: { query }, query: jest.fn() };
    await expect(
      new BookingService(Object.assign(offline(), db)).dayAvailability(
        1,
        '2099-01-01',
        45,
      ),
    ).rejects.toThrow();
    expect(db.query).not.toHaveBeenCalled();
  });
});
