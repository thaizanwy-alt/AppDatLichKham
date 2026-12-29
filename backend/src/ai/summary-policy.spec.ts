import {
  summaryPolicy,
  summaryTimeout,
  groqSummaryModel,
} from './summary-policy';
import {
  validateFields,
  summaryEvidence,
  verifyTranscription,
} from './summary-evidence';
import { GeminiSummary, geminiCases } from './gemini-summary';
import { AiError } from './ai-inference';
import { AiController } from './ai.controller';
import type { AiService } from './ai.service';
import type { AiPdfService } from './ai-pdf.service';
import type { Principal } from '../auth/access';

const db = 'smart_healthcare_auth_test_20261226_001900';
const config = {
  DB_NAME: db,
  SMART_HEALTHCARE_TEST_DATABASE: db,
  AI_TEXT_SAMPLE_DATABASE: db,
  GROQ_API_KEY: 'synthetic',
  AI_TEXT_GROQ_DEMO_PATIENT_IDS: '1',
  AI_TEXT_EXTERNAL_ENABLED: '1',
  AI_TEXT_SUMMARY_MODE: 'groq',
};
const minimal = { symptoms: 'Ho', onset: null, progression: null };

describe('QA intake boundary', () => {
  it.each(['disabled', '', 'unrecognized'])(
    'no external request in %s',
    (mode) => {
      expect(
        summaryPolicy(db, { ...config, AI_TEXT_SUMMARY_MODE: mode }).mode,
      ).toBe('UNAVAILABLE');
    },
  );
  it.each([
    'GROQ_API_KEY',
    'AI_TEXT_EXTERNAL_ENABLED',
    'AI_TEXT_SAMPLE_DATABASE',
    'DB_NAME',
    'AI_TEXT_GROQ_DEMO_PATIENT_IDS',
  ])('requires %s', (k) => {
    expect(summaryPolicy(db, { ...config, [k]: '' }).sampleMode).toBe(
      'UNAVAILABLE',
    );
  });
  it('never promotes mock or forwards free text', () => {
    expect(
      summaryPolicy(db, { ...config, AI_TEXT_SUMMARY_MODE: 'mock' }),
    ).toEqual({ mode: 'MOCK', sampleMode: 'UNAVAILABLE' });
    expect(summaryPolicy(db, config)).toMatchObject({
      mode: 'MOCK',
      sampleMode: 'GROQ',
      model: groqSummaryModel,
    });
    expect(summaryPolicy(db, { ...config, NODE_ENV: 'production' }).mode).toBe(
      'UNAVAILABLE',
    );
    expect(summaryPolicy(db, { ...config, API_HOST: '0.0.0.0' }).mode).toBe(
      'UNAVAILABLE',
    );
    expect(['0', '-2', 'NaN', '20000', '12000'].map(summaryTimeout)).toEqual([
      8500, 8500, 8500, 8500, 12000,
    ]);
  });
  it('requires provider-specific opt-in and disallows additional payload', async () => {
    const previewSummaryCase = jest.fn();
    const c = new AiController(
      { previewSummaryCase } as unknown as AiService,
      {} as AiPdfService,
    );
    const user = { patientId: 1 } as Principal;
    for (const body of [
      {},
      null,
      { consent: false, provider: 'GROQ' },
      { consent: true, provider: 'GROQ', symptoms: 'demo' },
      { consent: true, provider: 'other' },
    ])
      expect(() => c.previewSummaryCase(user, 'phu-dinh', body)).toThrow();
    expect(previewSummaryCase).not.toHaveBeenCalled();
    await c.previewSummaryCase(user, 'phu-dinh', {
      consent: true,
      provider: 'GROQ',
    });
    expect(previewSummaryCase).toHaveBeenCalledWith(1, 'phu-dinh', 'GROQ');
  });
  it.each([
    minimal,
    ...Object.values(geminiCases).map((s) => s.input),
    {
      ...minimal,
      symptoms:
        'Đau 🧪 & ê; không sốt. Kèm ngứa. Đã uống thuốc mẫu. Không chắc.',
    },
    {
      ...minimal,
      symptoms: 'Ho khan, khong sot, khong kho tho',
      onset: 'Hôm qua',
    },
    { ...minimal, symptoms: 'a'.repeat(2000) },
  ])('preserves user fields %#', (input) => {
    const before = JSON.stringify(input);
    const out = validateFields(input);
    expect(out).toEqual(input);
    verifyTranscription(input, out, 'MOCK');
    expect(JSON.stringify(input)).toBe(before);
  });
  it('attaches exact source cues without resolving conflicts or prescribing', () => {
    const fields = {
      ...minimal,
      symptoms:
        'Không sốt, sau đó có sốt. Kèm ngứa. Đã uống thuốc mẫu. Chua ro.',
    };
    const evidence = summaryEvidence(fields);
    expect(evidence.map((x) => x.text).join(' ')).toBe(fields.symptoms);
    expect(evidence.flatMap((x) => x.tags)).toEqual([
      'negationCue',
      'associatedCue',
      'medicationCue',
      'uncertaintyCue',
    ]);
    expect(summaryEvidence(minimal)).toEqual([]);
  });
  it.each([
    null,
    {},
    [],
    { symptoms: 'Ho' },
    { ...minimal, other: true },
    ...['', '  ', null, 123, 'a'.repeat(2001), 'a\0b'].map((symptoms) => ({
      ...minimal,
      symptoms,
    })),
    { ...minimal, onset: 'x'.repeat(501) },
    { ...minimal, progression: false },
  ])('rejects invalid output %#', (x) => {
    expect(() => validateFields(x)).toThrow(AiError);
  });
  it.each(['Có sốt', 'Tự chẩn đoán', 'Dùng thuốc', 'Không chắc'])(
    'rejects changed information %#',
    (symptoms) => {
      expect(() =>
        verifyTranscription(minimal, { ...minimal, symptoms }, 'MOCK'),
      ).toThrow();
    },
  );
  it('rejects identifiers outside approved cases', () => {
    const text = { ...minimal, symptoms: 'Ho. DEMO@example.invalid' };
    expect(() => verifyTranscription(text, text, 'GROQ')).toThrow();
  });
  it('concurrent or interrupted transport fails closed, without leaking the error or retrying', async () => {
    const transport = jest.fn(() =>
      Promise.reject(new Error('sensitive-test-marker')),
    );
    const adapter = new GeminiSummary(transport);
    const call = () =>
      adapter.run('phu-dinh', 1, 'synthetic', groqSummaryModel, 'GROQ');
    const pending = call();
    await expect(call()).rejects.toMatchObject({ status: 429 });
    await expect(pending).rejects.toMatchObject({
      status: 503,
      response: { code: 'AI_SUMMARY_UNAVAILABLE' },
    });
    expect(transport).toHaveBeenCalledTimes(1);
  });
  it.each([401, 403, 404, 429, 500])(
    'maps HTTP %i with no provider details',
    async (status) => {
      const transport = jest.fn(() =>
        Promise.resolve(new Response('sensitive-test-marker', { status })),
      );
      const request = new GeminiSummary(transport).run(
        'phu-dinh',
        1,
        'synthetic',
        groqSummaryModel,
        'GROQ',
      );
      await expect(request).rejects.toMatchObject({
        status: status === 429 ? 429 : 503,
      });
      await expect(request).rejects.not.toThrow('sensitive-test-marker');
      expect(transport).toHaveBeenCalledTimes(1);
    },
  );
});
