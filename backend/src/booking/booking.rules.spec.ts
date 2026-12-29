import { bookingSlots, bookingTime, editable } from './booking.rules';
import { bookingPdfLines } from './booking-pdf.service';
const now = new Date('2026-10-25T00:00:00Z');
describe('Booking contract without database', () => {
  it('keeps 32 quarter-hour slots and explicit Vietnam wall time', () => {
    expect(bookingSlots()).toHaveLength(32);
    expect(bookingSlots()[31]).toBe('16:45');
    expect(bookingTime('2026-10-26T01:15:00.000Z', now).wall).toBe(
      '2026-10-26 08:15:00',
    );
    expect(bookingTime('2026-10-26T08:15:00+07:00', now).endWall).toBe(
      '2026-10-26 08:30:00',
    );
  });
  it.each([
    '2026-02-30T07:00:00+07:00',
    '2026-10-26 07:00:00',
    '2026-10-26T07:05:00+07:00',
    '2026-10-26T12:00:00+07:00',
    '2026-10-26T07:00:01+07:00',
    '2026-10-26T07:00:00.001+07:00',
    '2025-10-26T07:00:00+07:00',
    '2026-10-26T15:01:00+14:01',
  ])('rejects invalid/past time %s', (value) => {
    expect(() => bookingTime(value, now)).toThrow();
  });
  it.each([-2, -1, 2, 3])('ended status %s cannot be edited', (status) => {
    expect(() => editable(status, new Date('2027-01-01'), now)).toThrow();
  });
  it('legacy follow-up occupies a place and remains editable before start', () => {
    expect(() => editable(4, new Date('2027-01-01'), now)).not.toThrow();
    expect(() => editable(1, new Date('2025-01-01'), now)).toThrow();
  });
  it('PDF uses current time, doctor, note and distinct cancellation status', () => {
    const lines = bookingPdfLines({
      id: 7,
      patientId: 8,
      doctorName: 'Synthetic Doctor',
      apTime: '2026-10-26T00:15:00Z',
      confirmCondition: -2,
      note: 'Updated synthetic note',
    }).join('\n');
    expect(lines).toContain('2026-10-26 07:15');
    expect(lines).toContain('Synthetic Doctor');
    expect(lines).toContain('Đã hủy');
    expect(lines).toContain('Updated synthetic note');
  });
});
