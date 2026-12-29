import { BookingService } from '../booking/booking.service';
import { offline, mockQuery } from '../../test/offline';
import { proposalContent } from './followup.service';
import { bookingPdfLines } from '../booking/booking-pdf.service';
import { VisitService } from './visit.service';
describe('followup contract without database', () => {
  it('calendar range uses Vietnam day, validates advice and keeps recommendation soft', () => {
    const now = new Date('2026-10-26T18:00:00Z');
    expect(() =>
      proposalContent(
        { fromDate: '2026-10-26', toDate: '2026-10-28', advice: 'x' },
        now,
      ),
    ).toThrow();
    expect(
      proposalContent(
        { fromDate: '2026-10-27', toDate: '2026-10-28', advice: ' Lời dặn ' },
        now,
      ).advice,
    ).toBe('Lời dặn');
    for (const v of [
      { fromDate: '2026-02-30', toDate: '2026-12-01', advice: 'x' },
      { fromDate: '2026-12-01', toDate: '2026-11-30', advice: 'x' },
      { fromDate: '2026-12-01', toDate: '2026-12-01', advice: ' ' },
    ])
      expect(() => proposalContent(v, now)).toThrow();
  });
  it('pending count is independent of any list/page and uses only verified Doctor', async () => {
    const db = { query: mockQuery().mockResolvedValue([{ count: 52 }]) };
    const service = new VisitService(
      Object.assign(offline(), db),
      new BookingService(offline()),
    );
    expect(
      await service.pendingCount({
        id: 'test',
        role: 'DOCTOR',
        patientId: null,
        doctorId: 71,
      }),
    ).toEqual({ count: 52 });
    expect(db.query.mock.calls[0][0]).toContain('count(*)');
    expect(db.query.mock.calls[0][0]).not.toContain('LIMIT');
    expect(db.query.mock.calls[0][1]).toEqual([71]);
    await expect(
      service.pendingCount({
        id: 'test',
        role: 'PATIENT',
        patientId: 1,
        doctorId: null,
      }),
    ).rejects.toThrow();
  });
  it('followup appointment PDF carries source and booking-time recommendation, not AI diagnosis', () => {
    const text = bookingPdfLines({
      id: 22,
      doctorName: null,
      confirmCondition: 0,
      patientId: 3,
      apTime: '2026-11-01T00:00:00Z',
      parentAppointmentId: 10,
      followupRecommendationId: 4,
      followupContext: {
        fromDate: '2026-11-01',
        toDate: '2026-11-02',
        advice: 'Lời dặn tái khám',
      },
    }).join('\n');
    expect(text).toContain('Tái khám từ lượt: 10');
    expect(text).toContain('Lời dặn tái khám');
    expect(text).not.toContain('Chẩn đoán AI');
  });
});
