import { ExecutionContextHost } from '@nestjs/core/helpers/execution-context-host';
import { AiService } from '../ai/ai.service';
import { AiInference } from '../ai/ai-inference';
import { BookingService } from '../booking/booking.service';
import { offline } from '../../test/offline';
import { encounterContent, VisitError } from './visit.rules';
import { VisitService } from './visit.service';
import { VisitPdfService } from './visit-pdf.service';
import { SafeErrorFilter } from '../auth/safe-error.filter';
describe('visit rules without DB', () => {
  it('deadlock victim returns retryable 409 without SQL and without retrying mutations', () => {
    const response = {
      status: jest.fn().mockReturnThis(),
      setHeader: jest.fn(),
      json: jest.fn<void, [{ code: string }]>(),
    };
    new SafeErrorFilter().catch(
      { driverError: { code: '40P01' }, query: 'sensitive synthetic SQL' },
      new ExecutionContextHost([{}, response]),
    );
    expect(response.status).toHaveBeenCalledWith(409);
    expect(response.json.mock.calls[0][0].code).toBe('RETRYABLE_TRANSACTION');
    expect(JSON.stringify(response.json.mock.calls)).not.toContain('sensitive');
  });
  it('draft permits missing fields, final requires all three without inventing conclusions', () => {
    expect(
      encounterContent(
        { observations: ' ghi nhận ', conclusion: '', instructions: '' },
        false,
      ).observations,
    ).toBe('ghi nhận');
    expect(() =>
      encounterContent(
        { observations: 'record', conclusion: ' ', instructions: 'advice' },
        true,
      ),
    ).toThrow(VisitError);
  });
  it.each(['PATIENT', 'ADMIN'] as const)(
    'role %s cannot invoke Doctor mutation',
    async (role) => {
      const db = { transaction: jest.fn() };
      await expect(
        new VisitService(
          Object.assign(offline(), db),
          new BookingService(offline()),
        ).action(
          1,
          { id: 'fake', role, doctorId: null, patientId: null },
          'CONFIRMED',
          { expectedRevision: 0 },
        ),
      ).rejects.toThrow();
      expect(db.transaction).not.toHaveBeenCalled();
    },
  );
  it('checks result ownership before opening private image storage', async () => {
    const readPdf = jest.fn().mockRejectedValue(new Error('Not found'));
    const image = jest.fn();
    await expect(
      new VisitPdfService(
        Object.assign(
          new VisitService(offline(), new BookingService(offline())),
          { readPdf },
        ),
        Object.assign(new AiService(offline(), new AiInference()), { image }),
      ).bytes(1, {
        id: 'test',
        role: 'ADMIN',
        patientId: null,
        doctorId: null,
      }),
    ).rejects.toThrow('Not found');
    expect(image).not.toHaveBeenCalled();
  });
});
describe('Patient finalized-result privacy projection', () => {
  const owner = {
    id: 'synthetic-account',
    role: 'PATIENT' as const,
    patientId: 741,
    doctorId: null,
  };
  function service(finalized: boolean) {
    const row = {
      id: 901,
      patientId: 741,
      doctorId: 51,
      confirmCondition: finalized ? 2 : 1,
    };
    const manager = {
      query: jest.fn((sql: string, args: unknown[]) =>
        Promise.resolve(
          (() => {
            if (sql.includes('FROM patient'))
              return [{ id: 741, name: 'Synthetic fixture' }];
            if (sql.includes('FROM encounter'))
              return [
                {
                  observations: 'Synthetic draft',
                  conclusion: 'Synthetic conclusion',
                  instructions: 'Synthetic instructions',
                  finalizedAt: finalized ? '2026-10-27T00:00:00Z' : null,
                  snapshot: {},
                },
              ];
            if (sql.includes('FROM appointment_event')) {
              expect(sql).toContain("action<>'DRAFT'");
              expect(args[1]).toBe(false);
              return [];
            }
            return [];
          })(),
        ),
      ),
    };
    const db = {
      transaction: (fn: (m: typeof manager) => Promise<unknown>) => fn(manager),
    };
    return new VisitService(
      Object.assign(offline(), db),
      Object.assign(new BookingService(offline()), {
        record: () => Promise.resolve(row),
      }),
    );
  }
  it('hides an actual draft encounter and draft events from Patient', async () => {
    const result = await service(false).read(901, owner);
    expect(result.encounter).toBeNull();
    expect(result.events).toEqual([]);
  });
  it('returns the official encounter only after finalization', async () => {
    const result = await service(true).read(901, owner);
    expect(result.encounter?.finalizedAt).toBeTruthy();
  });
  it('rejects a foreign Patient before reading clinical fields', async () => {
    await expect(
      service(true).read(901, { ...owner, patientId: 742 }),
    ).rejects.toMatchObject({ status: 404 });
  });
});
describe('Doctor direct cancellation of confirmed visits', () => {
  const doctor = {
    id: '00000000-0000-4000-8000-000000000051',
    role: 'DOCTOR' as const,
    doctorId: 51,
    patientId: null,
  };
  it('requires a non-blank reason before opening a transaction', async () => {
    const db = { transaction: jest.fn() };
    const s = new VisitService(
      Object.assign(offline(), db),
      new BookingService(offline()),
    );
    await expect(
      s.action(901, doctor, 'CLINIC_CANCEL', {
        expectedRevision: 1,
        reason: '   ',
      }),
    ).rejects.toMatchObject({
      status: 400,
      response: { code: 'CANCEL_REASON_REQUIRED' },
    });
    expect(db.transaction).not.toHaveBeenCalled();
  });
  it('sets status -2, cancelledAt, actor event, and notifies patient on valid confirmed visit', async () => {
    let revision = 2;
    let confirmCondition = 1;
    let cancelledAt: Date | null = null;
    const queries: { sql: string; args?: unknown[] }[] = [];
    const manager = {
      query: jest.fn((sql: string, args?: unknown[]) => {
        queries.push({ sql, args });
        if (sql.startsWith('SELECT action,"doctorId","payloadHash"'))
          return Promise.resolve([]);
        if (sql.startsWith('SELECT "finalizedAt" FROM encounter'))
          return Promise.resolve([]);
        if (sql.startsWith('UPDATE appointment SET "confirmCondition"=$2')) {
          confirmCondition = args![1] as number;
          revision++;
          cancelledAt = args![4] as Date;
          return Promise.resolve([]);
        }
        if (sql.startsWith('INSERT INTO appointment_event'))
          return Promise.resolve([{ id: 77 }]);
        if (sql.includes('FROM patient'))
          return Promise.resolve([{ id: 741, name: 'Synthetic patient' }]);
        return Promise.resolve([]);
      }),
    };
    const db = {
      transaction: jest.fn((fn: (m: typeof manager) => Promise<unknown>) =>
        fn(manager),
      ),
    };
    const booking = Object.assign(new BookingService(offline()), {
      record: jest.fn(() =>
        Promise.resolve({
          id: 901,
          patientId: 741,
          doctorId: 51,
          confirmCondition,
          revision,
          apTime: new Date('2026-12-31T08:00:00+07:00'),
          checkedInAt: null,
          startedAt: null,
          cancelledAt,
          care: null,
          coordination: null,
          cancelSource: confirmCondition === -2 ? 'DOCTOR' : null,
        }),
      ),
    });
    const s = new VisitService(Object.assign(offline(), db), booking);
    const result = await s.action(901, doctor, 'CLINIC_CANCEL', {
      expectedRevision: 2,
      reason: '  Bác sĩ có lịch hội chẩn đột xuất  ',
    });
    expect(result.appointment.confirmCondition).toBe(-2);
    expect(result.appointment.cancelledAt).toBeInstanceOf(Date);
    const updateCall = queries.find((q) =>
      q.sql.startsWith('UPDATE appointment SET'),
    );
    expect(updateCall?.sql).toContain(
      '"cancelledAt"=CASE WHEN $4=\'CLINIC_CANCEL\'',
    );
    expect(updateCall?.args?.[1]).toBe(-2);
    const eventCall = queries.find((q) =>
      q.sql.startsWith('INSERT INTO appointment_event'),
    );
    expect(eventCall?.args?.[2]).toBe(doctor.id);
    expect(eventCall?.args?.[4]).toBe('CLINIC_CANCEL');
    expect(eventCall?.args?.[6]).toBe('Bác sĩ có lịch hội chẩn đột xuất');
    const notifyCall = queries.find((q) =>
      q.sql.startsWith('INSERT INTO patient_notification'),
    );
    expect(notifyCall?.args).toEqual([741, 901, 77, 'CLINIC_CANCEL']);
  });
});
