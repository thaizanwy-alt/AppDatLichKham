import { AiInference, AiUnavailable } from './ai-inference';
import {
  PreparedOpenAiTextAdapter,
  TextResponsesTransport,
} from './ai-text.adapter';

const model = 'gpt-5.4-mini-2026-03-17';
const payload = {
  summary: 'Người dùng báo triệu chứng tổng hợp.',
  findings: ['Thông tin tự khai.'],
  missingInformation: ['Khởi phát khi nào?'],
  limitations: ['Cần bác sĩ đánh giá.'],
};
function response(value: unknown = payload) {
  return {
    status: 'completed',
    model,
    output: [
      {
        type: 'message',
        role: 'assistant',
        status: 'completed',
        content: [{ type: 'output_text', text: JSON.stringify(value) }],
      },
    ],
  };
}
function setup(value: unknown = response()) {
  const transport = {
    create: jest
      .fn<Promise<unknown>, Parameters<TextResponsesTransport['create']>>()
      .mockResolvedValue(value),
  };
  return {
    transport,
    adapter: new PreparedOpenAiTextAdapter(transport, model),
  };
}
const input = {
  kind: 'TEXT' as const,
  text: 'Triệu chứng tổng hợp, chưa rõ thời gian.',
  context: [],
};
describe('prepared API adapter with mock only; no app activation', () => {
  test('projects bounded structured request, false storage, no tools, immutable server provenance', async () => {
    const { adapter, transport } = setup();
    const result = await adapter.evaluate({
      ...input,
      context: [
        {
          text: 'Thông tin trước',
          output: {
            ...payload,
            labels: [],
            source: 'old',
            modelVersion: 'old',
          },
        },
      ],
    });
    expect(result).toEqual({
      ...payload,
      labels: [],
      source: 'openai.responses.symptom-intake',
      modelVersion: model,
    });
    const [body, signal] = transport.create.mock.calls[0];
    expect(body).toMatchObject({
      model,
      store: false,
      stream: false,
      background: false,
      tools: [],
      max_output_tokens: 512,
      text: { format: { type: 'json_schema', strict: true } },
    });
    if (!Array.isArray(body.input)) throw Error('missing messages');
    expect(
      body.input.map((v: unknown) =>
        v && typeof v === 'object' && 'role' in v ? v.role : null,
      ),
    ).toEqual(['user', 'assistant', 'user']);
    expect(signal.aborted).toBe(true);
    expect(JSON.stringify(body)).not.toContain('modelVersion');
  });
  test.each([
    { ...input, kind: 'IMAGE' as const },
    { ...input, image: Buffer.from('synthetic') },
    { ...input, text: '' },
    { ...input, text: 'x'.repeat(4001) },
    {
      ...input,
      context: Array.from({ length: 4 }, () => ({ text: 'x'.repeat(4000) })),
    },
  ])(
    'rejects image, invalid or excessive context without transport',
    async (value) => {
      const { adapter, transport } = setup();
      await expect(adapter.evaluate(value)).rejects.toBeInstanceOf(Error);
      expect(transport.create).not.toHaveBeenCalled();
    },
  );
  test.each([
    { ...payload, diagnosis: 'invented' },
    { ...payload, labels: [{ score: 0.9 }] },
    { ...payload, limitations: [] },
    { ...payload, missingInformation: [' '] },
    { ...payload, findings: Array(21).fill('x') },
    { ...payload, summary: '' },
  ])('rejects incompatible or unbounded structured content', async (value) => {
    await expect(
      setup(response(value)).adapter.evaluate(input),
    ).rejects.toBeInstanceOf(Error);
  });
  test.each([
    { ...response(), status: 'incomplete' },
    { ...response(), model: 'unreviewed-model' },
    { ...response(), output: [] },
    { ...response(), output: [{ type: 'function_call', arguments: '{}' }] },
    {
      ...response(),
      output: [
        {
          type: 'message',
          role: 'assistant',
          status: 'completed',
          content: [{ type: 'refusal' }],
        },
      ],
    },
    {
      ...response(),
      output: [
        {
          type: 'message',
          role: 'assistant',
          status: 'completed',
          content: [{ type: 'output_text', text: '{bad' }],
        },
      ],
    },
  ])(
    'incomplete/refusal/model/schema/tool failures produce no fallback',
    async (value) => {
      await expect(setup(value).adapter.evaluate(input)).rejects.toBeInstanceOf(
        Error,
      );
    },
  );
  test('transport failure is sanitized, with no retries', async () => {
    const { adapter, transport } = setup();
    transport.create.mockRejectedValue(new Error('PRIVATE_SENTINEL'));
    await expect(adapter.evaluate(input)).rejects.toMatchObject({
      code: 'TEXT_PROVIDER_UNAVAILABLE',
      message: 'TEXT_PROVIDER_UNAVAILABLE',
    });
    expect(transport.create).toHaveBeenCalledTimes(1);
  });
  test('deadline cancels transport and rejects even if transport never settles', async () => {
    jest.useFakeTimers();
    try {
      const transport = {
        create: jest.fn<
          Promise<unknown>,
          Parameters<TextResponsesTransport['create']>
        >(() => new Promise<unknown>(() => {})),
      };
      const promise = new PreparedOpenAiTextAdapter(
        transport,
        model,
        10,
      ).evaluate(input);
      const check = expect(promise).rejects.toMatchObject({
        code: 'TEXT_TIMEOUT',
      });
      await jest.advanceTimersByTimeAsync(10);
      await check;
      expect(transport.create.mock.calls[0][1].aborted).toBe(true);
      expect(jest.getTimerCount()).toBe(0);
    } finally {
      jest.useRealTimers();
    }
  });
  test('invalid model configuration refused; default runtime still blocked', async () => {
    expect(
      () =>
        new PreparedOpenAiTextAdapter(
          {
            create: jest.fn<
              Promise<unknown>,
              Parameters<TextResponsesTransport['create']>
            >(),
          },
          'not-selected',
        ),
    ).toThrow();
    expect(new AiInference().capabilities()).toMatchObject({
      text: false,
      image: false,
      reason: 'NO_VALIDATED_MODEL',
    });
    await expect(new AiInference().evaluate(input)).rejects.toBeInstanceOf(
      AiUnavailable,
    );
  });
});
