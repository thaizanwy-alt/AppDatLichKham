import type { Principal } from '../auth/access';
import { offline } from '../../test/offline';
import { AiInference, AiUnavailable, validateAiOutput } from './ai-inference';
import {
  AiService,
  normalizeAiImage,
  assertAiAttachment,
  AI_IMAGE_LIMIT,
} from './ai.service';
import { AiPdfService, aiReportLines } from './ai-pdf.service';
import sharp from 'sharp';
const output = {
  summary: 'Dữ liệu tổng hợp kiểm thử adapter',
  findings: [],
  missingInformation: ['Cần thêm thông tin'],
  limitations: ['Không dùng lâm sàng'],
  labels: [{ label: 'nhãn kiểm thử', score: -2, scoreKind: 'logit' as const }],
  source: 'ISOLATED_TEST_ADAPTER',
  modelVersion: 'unit-only',
};
const patient: Principal = {
    id: 'fake',
    doctorId: null,
    role: 'PATIENT',
    patientId: 1,
  },
  other: Principal = {
    id: 'fake',
    doctorId: null,
    role: 'PATIENT',
    patientId: 2,
  },
  doctor: Principal = {
    id: 'fake',
    patientId: null,
    role: 'DOCTOR',
    doctorId: 3,
  };
function harness(adapter: Pick<AiInference, 'evaluate'> = new AiInference()) {
  let msg: Record<string, unknown> | null = null,
    report: Record<string, unknown> | null = null;
  const parse = (v: unknown): unknown => {
    if (typeof v !== 'string') throw Error('fixture JSON');
    return JSON.parse(v);
  };
  const query = jest.fn((sql: string, args: unknown[] = []) =>
    Promise.resolve(
      ((): Record<string, unknown>[] => {
        if (sql.includes('SELECT id,title'))
          return args[1] === 1 ? [{ id: 8 }] : [];
        if (sql.includes('SELECT "payloadHash"')) return msg ? [msg] : [];
        if (sql.includes('SELECT 1 FROM ai_assessment')) return [];
        if (sql.includes('INSERT INTO ai_message')) {
          msg = { id: 9, payloadHash: args[3] };
          return [msg];
        }
        if (sql.includes('INSERT INTO ai_assessment')) {
          report = {
            id: 10,
            patientId: 1,
            status: 'PROCESSING',
            input: parse(args[4]),
          };
          return [report];
        }
        if (sql.includes('SELECT text')) return [];
        if (sql.startsWith('UPDATE ai_assessment SET status=$2')) {
          report = {
            ...report,
            status: args[1],
            output: args[2] === null ? null : parse(args[2]),
            source: args[3],
            modelVersion: args[4],
            errorCode: args[5],
          };
          return [];
        }
        if (sql.includes('FROM ai_assessment WHERE "messageId"'))
          return report ? [report] : [];
        return [];
      })(),
    ),
  );
  const db = Object.assign(offline(), {
    query,
    transaction: (fn: (m: { query: typeof query }) => Promise<unknown>) =>
      fn({ query }),
  });
  Object.assign(db.manager, { query });
  return {
    service: new AiService(db, Object.assign(new AiInference(), adapter)),
    query,
    db,
  };
}
describe('AI infrastructure, no real inference', () => {
  test('runtime capabilities blocked and no fabricated output', async () => {
    const a = new AiInference();
    expect(a.capabilities()).toMatchObject({
      text: false,
      image: false,
      status: 'BLOCKED',
    });
    await expect(
      a.evaluate({ kind: 'TEXT', text: 'synthetic', context: [] }),
    ).rejects.toBeInstanceOf(AiUnavailable);
  });
  test('structured adapter projection strips extra fields, keeps scores explicit', () => {
    expect(validateAiOutput({ ...output, diagnosisProbability: 99 })).toEqual(
      output,
    );
    expect(
      aiReportLines({
        id: 1,
        completedAt: new Date(),
        source: 'unit',
        modelVersion: 'unit',
        kind: 'TEXT',
        input: { text: 'DEMO' },
        output,
      }).join('\n'),
    ).toContain('không phải xác suất');
  });
  test.each([
    { ...output, source: '' },
    {
      ...output,
      labels: [{ label: 'x', score: NaN, scoreKind: 'model_score' }],
    },
    {
      ...output,
      labels: [{ label: 'x', score: 0.5, scoreKind: 'probability' }],
    },
    { ...output, findings: null },
  ])('reject invalid output %j', (v) =>
    expect(() => validateAiOutput(v)).toThrow(),
  );
  test('blocked persisted, same request replays without inference or insert', async () => {
    const adapter = new AiInference(),
      evaluate = jest.spyOn(adapter, 'evaluate'),
      h = harness(adapter),
      dto = { text: 'DEMO mô tả', requestKey: 'a'.repeat(32) };
    expect(await h.service.send(8, 1, dto)).toMatchObject({
      status: 'BLOCKED',
      output: null,
      errorCode: 'NO_VALIDATED_MODEL',
    });
    await h.service.send(8, 1, dto);
    expect(evaluate).toHaveBeenCalledTimes(1);
    expect(
      h.query.mock.calls.filter(([s]) =>
        s.includes('INSERT INTO ai_assessment'),
      ),
    ).toHaveLength(1);
    await expect(
      h.service.send(8, 1, { ...dto, text: 'changed' }),
    ).rejects.toMatchObject({ status: 409 });
  });
  test('success only through isolated injected adapter; failure has no output', async () => {
    const h = harness({ evaluate: () => Promise.resolve(output) });
    expect(
      await h.service.send(8, 1, { text: 'DEMO', requestKey: 'b'.repeat(32) }),
    ).toMatchObject({ status: 'SUCCEEDED', output });
    const fail = harness({
      evaluate: () => Promise.reject(Error('not logged')),
    });
    expect(
      await fail.service.send(8, 1, {
        text: 'DEMO',
        requestKey: 'b'.repeat(32),
      }),
    ).toMatchObject({
      status: 'FAILED',
      output: null,
      errorCode: 'INFERENCE_FAILED',
    });
  });
  test('whitespace and cross-owner conversation rejected before insertion', async () => {
    const h = harness();
    await expect(
      h.service.send(8, 1, { text: ' ', requestKey: 'a'.repeat(32) }),
    ).rejects.toBeDefined();
    await expect(
      h.service.send(8, 2, { text: 'DEMO', requestKey: 'a'.repeat(32) }),
    ).rejects.toMatchObject({ status: 404 });
    expect(
      h.query.mock.calls.filter(([s]) => s.includes('INSERT')),
    ).toHaveLength(0);
  });
  test('report authorization Patient/assigned Doctor only, no chat exposed', async () => {
    const h = harness();
    h.query.mockImplementation((sql: string, args: unknown[] = []) =>
      Promise.resolve(
        sql.includes('FROM ai_assessment')
          ? [{ id: 10, patientId: 1, status: 'SUCCEEDED', output }]
          : sql.includes('FROM appointment') && args[1] === 3
            ? [{ id: 99 }]
            : [],
      ),
    );
    expect(await h.service.report(10, patient)).not.toHaveProperty('patientId');
    await expect(h.service.report(10, other)).rejects.toMatchObject({
      status: 404,
    });
    expect(await h.service.report(10, doctor)).toHaveProperty('output');
    await expect(
      h.service.report(10, { ...doctor, doctorId: 4 }),
    ).rejects.toMatchObject({ status: 404 });
  });
  test('attachment rejects missing and blocked; accepts owned successful only', async () => {
    const m = Object.assign(offline().manager, {
      query: jest
        .fn<Promise<unknown[]>, [string, unknown[]]>()
        .mockResolvedValue([]),
    });
    await expect(assertAiAttachment(m, 1, 1)).rejects.toMatchObject({
      status: 404,
    });
    m.query.mockResolvedValue([{ id: 1, status: 'BLOCKED' }]);
    await expect(assertAiAttachment(m, 1, 1)).rejects.toMatchObject({
      status: 409,
    });
    m.query.mockResolvedValue([{ id: 1, status: 'SUCCEEDED' }]);
    expect(await assertAiAttachment(m, 1, 1)).toHaveProperty('id', 1);
    expect(m.query).toHaveBeenLastCalledWith(
      expect.stringContaining('"patientId"=$2'),
      [1, 1],
    );
  });
  test('PDF blocked on non-success, success PDF from unit fixture only', async () => {
    const ai = {
        report: jest.fn().mockResolvedValue({ status: 'BLOCKED' }),
      },
      pdf = new AiPdfService(Object.assign(harness().service, ai));
    await expect(pdf.bytes(10, patient)).rejects.toMatchObject({ status: 409 });
    ai.report.mockResolvedValue({
      id: 10,
      status: 'SUCCEEDED',
      input: { text: 'SYNTHETIC' },
      kind: 'TEXT',
      output,
      source: 'UNIT',
      modelVersion: 'unit',
      completedAt: new Date(),
    });
    expect((await pdf.bytes(10, patient)).subarray(0, 4).toString()).toBe(
      '%PDF',
    );
  });
  test('image decode, no square crop, metadata stripped, alpha PNG flattened', async () => {
    const png = await sharp({
        create: { width: 120, height: 80, channels: 3, background: 'red' },
      })
        .png()
        .toBuffer(),
      r = await normalizeAiImage(png);
    expect(r.info).toMatchObject({ format: 'jpeg', width: 120, height: 80 });
    expect((await sharp(r.data).metadata()).exif).toBeUndefined();

    const transparentPng = await sharp({
      create: {
        width: 32,
        height: 32,
        channels: 4,
        background: { r: 0, g: 0, b: 0, alpha: 0 },
      },
    })
      .png()
      .toBuffer();
    const flattened = await normalizeAiImage(transparentPng);
    expect(flattened.info.format).toBe('jpeg');
    const stats = await sharp(flattened.data).stats();
    expect(stats.channels[0].mean).toBeGreaterThan(240);

    const webp = await sharp({
      create: { width: 40, height: 30, channels: 3, background: '#118877' },
    })
      .webp()
      .toBuffer();
    const fromWebp = await normalizeAiImage(webp);
    expect(fromWebp.info).toMatchObject({
      format: 'jpeg',
      width: 40,
      height: 30,
    });
  });
  test('invalid/oversize/truncated images rejected', async () => {
    await expect(normalizeAiImage()).rejects.toBeDefined();
    await expect(
      normalizeAiImage(Buffer.from('not an image')),
    ).rejects.toMatchObject({ status: 415 });
    await expect(
      normalizeAiImage(Buffer.alloc(AI_IMAGE_LIMIT + 1)),
    ).rejects.toMatchObject({ status: 413 });
    await expect(
      normalizeAiImage(Buffer.from([255, 216, 255, 0])),
    ).rejects.toMatchObject({ status: 400 });
  });
});
import { BookingService } from '../booking/booking.service';
describe('AI attachment uses existing booking transaction/gate', () => {
  function fixture(allowed = true) {
    const query = jest.fn((sql: string, params?: unknown[]) => {
      void params;
      if (sql.startsWith('SELECT a.*'))
        return Promise.resolve([
          { id: 99, aiAssessmentId: 10, wallTime: '2030-01-01T08:00:00' },
        ]);
      return Promise.resolve(
        sql.startsWith('SELECT id,status')
          ? allowed
            ? [{ id: 10, status: 'SUCCEEDED' }]
            : []
          : sql.startsWith('INSERT INTO appointment')
            ? [{ id: 99 }]
            : [],
      );
    });
    const m = { query },
      db = Object.assign(offline(), {
        transaction: jest.fn((fn: (manager: typeof m) => Promise<unknown>) =>
          fn(m),
        ),
      }),
      s = new BookingService(db);
    const profile = jest
        .spyOn(s as any, 'requireProfile')
        .mockResolvedValue(undefined),
      shift = jest
        .spyOn(s as any, 'shift')
        .mockResolvedValue({ name: 'UNIT DOCTOR' });
    jest.spyOn(s as any, 'conflict').mockResolvedValue(undefined);

    return { s, query, profile, shift, db };
  }
  const dto = {
    doctorId: 3,
    apTime: '2030-01-01T08:00:00+07:00',
    aiAssessmentId: 10,
  };
  test('stores only validated ID after profile/shift checks inside same transaction', async () => {
    const h = fixture();
    expect(await h.s.create(1, dto)).toMatchObject({ aiAssessmentId: 10 });
    expect(h.db.transaction).toHaveBeenCalledTimes(1);
    expect(h.profile).toHaveBeenCalled();
    expect(h.shift).toHaveBeenCalled();
    const insert = h.query.mock.calls.find(([s]) =>
      s.startsWith('INSERT INTO appointment'),
    )!;
    expect(insert[0]).toContain('"aiAssessmentId"');
    expect(insert[1]?.at(-1)).toBe(10);
  });
  test('missing-profile rejection creates no appointment, valid AI does not bypass gate', async () => {
    const h = fixture();
    h.profile.mockRejectedValue(new Error('PROFILE_INCOMPLETE'));
    await expect(h.s.create(1, dto)).rejects.toThrow('PROFILE_INCOMPLETE');
    expect(
      h.query.mock.calls.some(([s]) => s.startsWith('INSERT INTO appointment')),
    ).toBe(false);
    expect(h.shift).not.toHaveBeenCalled();
  });
  test('foreign AI stops before gate or slot lookup', async () => {
    const h = fixture(false);
    await expect(h.s.create(2, dto)).rejects.toMatchObject({ status: 404 });
    expect(h.profile).not.toHaveBeenCalled();
    expect(h.shift).not.toHaveBeenCalled();
  });
});
