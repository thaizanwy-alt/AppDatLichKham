import { BookingService } from '../booking/booking.service';
import { offline, mockQuery } from '../../test/offline';
import { ValidationPipe } from '@nestjs/common';
import { VisitService } from './visit.service';
import { FollowupService } from './followup.service';
import { NotificationQueryDto } from './visit.dto';
const patient = {
  id: 'synthetic',
  role: 'PATIENT' as const,
  patientId: 741,
  doctorId: null,
};
describe('Patient in-app notifications', () => {
  it('keyset and unread filter use owner parameter and bounded explicit projection', async () => {
    const db = { query: mockQuery().mockResolvedValue([]) },
      s = new VisitService(
        Object.assign(offline(), db),
        new BookingService(offline()),
      );
    await s.notifications(patient, { limit: 2, beforeId: 99, unread: 'true' });
    const [sql, args] = db.query.mock.calls[0];
    expect(args).toEqual([741, 99, true, 2]);
    expect(sql).toContain('a."patientId"=n."patientId"');
    expect(sql).toContain('n.id<$2');
    expect(sql).toContain('LEFT JOIN appointment_event');
    expect(sql).toContain('COALESCE(e."doctorId",r."doctorId",a."doctorId")');
    expect(sql).toContain("n.type IN ('REJECTED','CLINIC_CANCEL')");
    expect(sql).toContain("e.actor IS NOT NULL THEN 'DOCTOR'");
    expect(sql).not.toMatch(
      /password|advice|observations|instructions|snapshot/i,
    );
  });
  it('total unread count is independent of list limit/cursor', async () => {
    const db = { query: mockQuery().mockResolvedValue([{ count: 127 }]) },
      s = new VisitService(
        Object.assign(offline(), db),
        new BookingService(offline()),
      );
    expect(await s.notificationCount(patient)).toEqual({ count: 127 });
    expect(db.query.mock.calls[0][1]).toEqual([741]);
    expect(db.query.mock.calls[0][0]).not.toContain('LIMIT');
  });
  it('read-all targets only own unread rows and repeated call is safe', async () => {
    const db = {
        query: mockQuery()
          .mockResolvedValueOnce([{ updatedCount: 6 }])
          .mockResolvedValueOnce([{ updatedCount: 0 }]),
      },
      s = new VisitService(
        Object.assign(offline(), db),
        new BookingService(offline()),
      );
    expect(await s.readAllNotifications(patient)).toEqual({ updatedCount: 6 });
    expect(await s.readAllNotifications(patient)).toEqual({ updatedCount: 0 });
    for (const [sql, args] of db.query.mock.calls) {
      expect(sql).toContain('WHERE "patientId"=$1 AND "readAt" IS NULL');
      expect(args).toEqual([741]);
    }
  });
  it('foreign/missing read returns404 with owner predicate', async () => {
    const db = { query: mockQuery().mockResolvedValue([]) },
      s = new VisitService(
        Object.assign(offline(), db),
        new BookingService(offline()),
      );
    await expect(s.readNotification(5, patient)).rejects.toMatchObject({
      status: 404,
    });
    expect(db.query.mock.calls[0][1]).toEqual([5, 741]);
  });
  it.each(['DOCTOR', 'ADMIN'] as const)(
    'role %s cannot list/count/read/read-all',
    async (role) => {
      const db = { query: jest.fn() },
        s = new VisitService(
          Object.assign(offline(), db),
          new BookingService(offline()),
        ),
        u = { ...patient, role };
      await expect(s.notifications(u)).rejects.toMatchObject({ status: 403 });
      await expect(s.notificationCount(u)).rejects.toMatchObject({
        status: 403,
      });
      await expect(s.readNotification(1, u)).rejects.toMatchObject({
        status: 403,
      });
      await expect(s.readAllNotifications(u)).rejects.toMatchObject({
        status: 403,
      });
      expect(db.query).not.toHaveBeenCalled();
    },
  );
  const pipe = new ValidationPipe({
    transform: true,
    whitelist: true,
    forbidNonWhitelisted: true,
  });
  it.each([
    { limit: '0' },
    { limit: '101' },
    { beforeId: '0' },
    { beforeId: '2147483648' },
    { beforeId: 'x OR 1=1' },
    { unread: 'yes' },
    { patientId: 999 },
  ])('rejects invalid/client identity query %j', async (value) => {
    await expect(
      pipe.transform(value, { type: 'query', metatype: NotificationQueryDto }),
    ).rejects.toMatchObject({ status: 400 });
  });
  it('accepts a well-formed bounded query without interpreting false as true', async () => {
    const dto: unknown = await pipe.transform(
      { limit: '30', beforeId: '100', unread: 'false' },
      { type: 'query', metatype: NotificationQueryDto },
    );
    expect(dto).toEqual({ limit: 30, beforeId: 100, unread: 'false' });
  });
  it('proposal create/update retries emit one notification per actual revision for the source Patient', async () => {
    let row: { revision: number; [k: string]: unknown } | undefined;
    const notifications: unknown[][] = [];
    const manager = {
      query: jest.fn((sql: string, args: unknown[]) =>
        Promise.resolve(
          (() => {
            if (sql.startsWith('SELECT id,"patientId"'))
              return [
                { id: 12, patientId: 741, doctorId: 51, confirmCondition: 2 },
              ];
            if (sql.includes('FROM encounter'))
              return [{ finalizedAt: '2026-10-27T00:00:00Z' }];
            if (sql.includes('FROM followup_recommendation'))
              return row ? [{ ...row }] : [];
            if (sql.startsWith('INSERT INTO followup_recommendation')) {
              row = {
                id: 8,
                sourceAppointmentId: 12,
                patientId: 741,
                doctorId: 51,
                fromDate: args[3],
                toDate: args[4],
                advice: args[5],
                revision: 0,
              };
              return [{ id: 8 }];
            }
            if (sql.startsWith('UPDATE followup_recommendation')) {
              if (!row) throw Error('missing proposal fixture');
              row = {
                ...row,
                fromDate: args[1],
                toDate: args[2],
                advice: args[3],
                revision: row.revision + 1,
              };
              return [];
            }
            if (sql.includes('INSERT INTO patient_notification')) {
              notifications.push(args);
              return [];
            }
            return [];
          })(),
        ),
      ),
    };
    const db = {
        transaction: jest.fn((fn: (m: typeof manager) => Promise<unknown>) =>
          fn(manager),
        ),
      },
      s = new FollowupService(Object.assign(offline(), db)),
      doctor = {
        id: 'synthetic-doctor',
        role: 'DOCTOR' as const,
        doctorId: 51,
        patientId: null,
      };
    const dto = {
      fromDate: '2099-01-01',
      toDate: '2099-01-02',
      advice: 'Synthetic followup',
    };
    await s.save(12, doctor, dto);
    await s.save(12, doctor, dto);
    const edit = {
      ...dto,
      advice: 'Synthetic updated followup',
      expectedRevision: 0,
    };
    await s.save(12, doctor, edit, true);
    await s.save(12, doctor, edit, true);
    expect(notifications).toEqual([
      [741, 12, 8, 0],
      [741, 12, 8, 1],
    ]);
    await expect(
      s.save(
        12,
        doctor,
        { ...edit, advice: 'different', expectedRevision: 99 },
        true,
      ),
    ).rejects.toThrow();
    expect(notifications).toHaveLength(2);
    expect(db.transaction).toHaveBeenCalledTimes(5);
  });
});
