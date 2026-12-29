function requestBody(init?: RequestInit) {
  if (typeof init?.body !== 'string') throw Error('Expected JSON request');
  const body: unknown = JSON.parse(init.body);
  if (!body || typeof body !== 'object') throw Error('Expected object');
  return body;
}
function message(init?: RequestInit): unknown {
  const body = requestBody(init);
  if (!('messages' in body) || !Array.isArray(body.messages)) throw Error();
  const m: unknown = body.messages[1];
  if (
    !m ||
    typeof m !== 'object' ||
    !('content' in m) ||
    typeof m.content !== 'string'
  )
    throw Error();
  return JSON.parse(m.content);
}
import { GeminiSummary, geminiCases, groqSummaryModel } from './gemini-summary';
import type { GeminiCaseId } from './gemini-summary';

const model = 'gemini-3.5-flash-lite';
const valid = geminiCases['phu-dinh'].input;
const reply = (data: unknown) =>
  Response.json({
    modelVersion: model,
    candidates: [
      {
        finishReason: 'STOP',
        content: { parts: [{ text: JSON.stringify(data) }] },
      },
    ],
  });

describe('Groq strict synthetic summaries, no network', () => {
  it('sends only the catalog fields and accepts a strict completion', async () => {
    const transport = jest.fn((url: unknown, init?: RequestInit) => {
      expect(url).toBe('https://api.groq.com/openai/v1/chat/completions');
      expect(init?.redirect).toBe('error');
      const body = requestBody(init);
      expect(message(init)).toEqual(valid);
      expect('response_format' in body && body.response_format).toMatchObject({
        type: 'json_schema',
        json_schema: {
          strict: true,
          schema: {
            additionalProperties: false,
            required: ['symptoms', 'onset', 'progression'],
          },
        },
      });
      return Promise.resolve(
        Response.json({
          model: groqSummaryModel,
          choices: [
            {
              finish_reason: 'stop',
              message: { content: JSON.stringify(valid) },
            },
          ],
        }),
      );
    });
    await expect(
      new GeminiSummary(transport).run(
        'phu-dinh',
        1,
        'synthetic',
        groqSummaryModel,
        'GROQ',
      ),
    ).resolves.toMatchObject({ model: groqSummaryModel, output: valid });
    expect(transport).toHaveBeenCalledTimes(1);
  });

  it.each([
    { model: 'another-model', finish: 'stop', symptoms: valid.symptoms },
    { model: groqSummaryModel, finish: 'length', symptoms: valid.symptoms },
    { model: groqSummaryModel, finish: 'stop', symptoms: 'Ho khan, có sốt.' },
  ])(
    'rejects mismatched model, incomplete output or changed negation %#',
    async (sample) => {
      const adapter = new GeminiSummary(() =>
        Promise.resolve(
          Response.json({
            model: sample.model,
            choices: [
              {
                finish_reason: sample.finish,
                message: {
                  content: JSON.stringify({
                    ...valid,
                    symptoms: sample.symptoms,
                  }),
                },
              },
            ],
          }),
        ),
      );
      await expect(
        adapter.run('phu-dinh', 1, 'synthetic', groqSummaryModel, 'GROQ'),
      ).rejects.toMatchObject({
        response: { code: 'AI_SUMMARY_INVALID_OUTPUT' },
      });
    },
  );
  it('uses the reviewed accented catalog text without asking Groq to guess', async () => {
    const sample = geminiCases['khong-dau'];
    const transport = jest.fn((_url: unknown, init?: RequestInit) => {
      expect(message(init)).toEqual(sample.accented);
      return Promise.resolve(
        Response.json({
          model: groqSummaryModel,
          choices: [
            {
              finish_reason: 'stop',
              message: { content: JSON.stringify(sample.accented) },
            },
          ],
        }),
      );
    });
    await expect(
      new GeminiSummary(transport).run(
        'khong-dau',
        1,
        'synthetic',
        groqSummaryModel,
        'GROQ',
      ),
    ).resolves.toMatchObject({ output: sample.accented });
  });
});

describe('Gemini synthetic summaries, no network', () => {
  it.each(Object.keys(geminiCases) as GeminiCaseId[])(
    'uses only the catalog payload for %s',
    async (id) => {
      const sample = geminiCases[id];
      const expected = 'accented' in sample ? sample.accented : sample.input;
      const transport = jest.fn((_url: unknown, init?: RequestInit) => {
        const body = requestBody(init);
        expect(body).toMatchObject({
          contents: [{ parts: [{ text: JSON.stringify(sample.input) }] }],
          generationConfig: {
            responseMimeType: 'application/json',
            responseJsonSchema: {
              required: ['symptoms', 'onset', 'progression'],
            },
          },
        });
        return Promise.resolve(reply(expected));
      });
      await expect(
        new GeminiSummary(transport).run(id, 1, 'synthetic', model),
      ).resolves.toMatchObject({
        output: expected,
        model,
        elapsedMs: expect.any(Number) as unknown,
      });
      expect(transport).toHaveBeenCalledTimes(1);
    },
  );

  it.each([
    { ...valid, symptoms: 'Ho khan, có sốt.' },
    { ...valid, onset: 'Một ngày trước' },
    { ...valid, progression: [] },
    { ...valid, diagnosis: 'Bịa đặt' },
    { ...valid, symptoms: 'a'.repeat(2001) },
  ])('rejects format or altered meaning %#', async (value) => {
    const adapter = new GeminiSummary(() => Promise.resolve(reply(value)));
    await expect(
      adapter.run('phu-dinh', 1, 'synthetic', model),
    ).rejects.toMatchObject({
      response: { code: 'AI_SUMMARY_INVALID_OUTPUT' },
    });
  });

  it('rejects unauthorized model and quota without exposing response content', async () => {
    for (const [status, code] of [
      [429, 'AI_SUMMARY_RATE_LIMIT'],
      [403, 'AI_SUMMARY_MODEL_DENIED'],
    ] as const) {
      const adapter = new GeminiSummary(() =>
        Promise.resolve(new Response('secret-provider-body', { status })),
      );
      await expect(
        adapter.run('phu-dinh', 1, 'synthetic', model),
      ).rejects.toMatchObject({ response: { code } });
    }
  });

  it('times out and never retries automatically', async () => {
    const transport = jest.fn(
      async (_url: unknown, init?: RequestInit) =>
        new Promise<Response>((_, reject) => {
          init?.signal?.addEventListener(
            'abort',
            () => reject(new Error('abort')),
            { once: true },
          );
        }),
    );
    await expect(
      new GeminiSummary(transport, 15).run('phu-dinh', 1, 'synthetic', model),
    ).rejects.toMatchObject({ response: { code: 'AI_SUMMARY_TIMEOUT' } });
    expect(transport).toHaveBeenCalledTimes(1);
  });

  it('does not call for unknown ID, missing key, or after the local limit', async () => {
    const transport = jest.fn(() => Promise.resolve(reply(valid)));
    const adapter = new GeminiSummary(transport);
    await expect(
      adapter.run('toString' as GeminiCaseId, 1, 'synthetic', model),
    ).rejects.toThrow();
    await expect(adapter.run('phu-dinh', 1, '', model)).rejects.toThrow();
    for (let i = 0; i < 4; i++)
      await adapter.run('phu-dinh', 1, 'synthetic', model);
    await expect(
      adapter.run('phu-dinh', 1, 'synthetic', model),
    ).rejects.toMatchObject({ response: { code: 'AI_SUMMARY_RATE_LIMIT' } });
    expect(transport).toHaveBeenCalledTimes(4);
  });
});
