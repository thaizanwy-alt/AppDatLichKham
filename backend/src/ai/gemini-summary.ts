import { groqSummaryModel, summaryTimeout } from './summary-policy';
import { AiError } from './ai-inference';
import type { SymptomSummaryDto } from './ai.dto';

export const geminiCases = {
  'phu-dinh': {
    label: 'Phủ định triệu chứng',
    input: {
      symptoms: 'Ho khan, không sốt, không khó thở.',
      onset: 'Hai ngày trước',
      progression: 'Ho tăng vào buổi tối.',
    },
  },
  'khong-dau': {
    label: 'Lời khai không dấu',
    input: {
      symptoms: 'Ho khan, khong sot.',
      onset: 'Tu hom qua',
      progression: 'Chua nang hon.',
    },
    accented: {
      symptoms: 'Ho khan, không sốt.',
      onset: 'Từ hôm qua',
      progression: 'Chưa nặng hơn.',
    },
  },
  'thieu-moc': {
    label: 'Thiếu thời điểm bắt đầu',
    input: {
      symptoms: 'Ngứa vùng cẳng tay.',
      onset: null,
      progression: 'Chưa nặng hơn.',
    },
  },
  'mau-thuan': {
    label: 'Lời khai mâu thuẫn',
    input: {
      symptoms:
        'Lúc đầu nói không sốt, sau đó nói có sốt. Hai lời khai chưa được làm rõ.',
      onset: 'Sáng nay',
      progression: 'Chưa rõ diễn biến.',
    },
  },
} satisfies Record<
  string,
  { label: string; input: SymptomSummaryDto; accented?: SymptomSummaryDto }
>;

export type GeminiCaseId = keyof typeof geminiCases;
export { groqSummaryModel } from './summary-policy';
type SummaryProvider = 'GEMINI' | 'GROQ';
const fields = ['symptoms', 'onset', 'progression'] as const;
const schema = {
  type: 'object',
  additionalProperties: false,
  required: fields,
  properties: {
    symptoms: { type: 'string' },
    onset: { type: ['string', 'null'] },
    progression: { type: ['string', 'null'] },
  },
};
const systemInstruction = [
  'Chuẩn hóa bản tóm tắt tiếng Việt từ đúng ba trường JSON.',
  'Chép nguyên văn các trường đã có dấu. Chỉ thêm dấu tiếng Việt nếu nguồn không dấu.',
  'Giữ nguyên phủ định, mốc thời gian và cả hai vế mâu thuẫn. Không suy diễn hay chẩn đoán.',
  'Trường null phải trả null. Trả đúng ba trường theo schema.',
].join(' ');

export class GeminiSummary {
  private readonly attempts = new Map<number, number>();
  private window = -1;
  private total = 0;
  private active = false;
  constructor(
    private readonly transport: typeof fetch = fetch,
    private readonly timeoutMs = summaryTimeout(),
  ) {}

  async run(
    caseId: GeminiCaseId,
    patientId: number,
    key: string,
    model: string,
    provider: SummaryProvider = 'GEMINI',
  ) {
    if (!Object.hasOwn(geminiCases, caseId))
      throw new AiError('AI_SUMMARY_CASE_UNKNOWN', 404);
    const groq = provider === 'GROQ';
    if (
      !(groq
        ? model === groqSummaryModel
        : /^gemini-[a-z0-9.-]{1,65}$/.test(model)) ||
      !key.trim()
    ) {
      throw new AiError('AI_SUMMARY_UNAVAILABLE', 503);
    }
    const window = Math.floor(Date.now() / 60000);
    if (this.window !== window) {
      this.window = window;
      this.attempts.clear();
      this.total = 0;
    }
    const patientAttempts = this.attempts.get(patientId) ?? 0;
    if (this.active || this.total >= 8 || patientAttempts >= 4) {
      throw new AiError('AI_SUMMARY_RATE_LIMIT', 429);
    }
    this.total++;
    this.attempts.set(patientId, patientAttempts + 1);
    this.active = true;
    const sample: { input: SymptomSummaryDto; accented?: SymptomSummaryDto } =
      geminiCases[caseId];
    const started = performance.now();
    const signal = AbortSignal.timeout(this.timeoutMs);
    try {
      const response = await this.transport(
        groq
          ? 'https://api.groq.com/openai/v1/chat/completions'
          : `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
        {
          method: 'POST',
          redirect: 'error',
          signal,
          headers: groq
            ? {
                'content-type': 'application/json',
                Authorization: `Bearer ${key}`,
              }
            : { 'content-type': 'application/json', 'x-goog-api-key': key },
          body: JSON.stringify(
            groq
              ? {
                  model,
                  messages: [
                    { role: 'system', content: systemInstruction },
                    // The fixed synthetic catalog has a reviewed accented variant.
                    // Preserve the original source for the stored reference, but do
                    // not ask Groq to guess accents that could change its meaning.
                    {
                      role: 'user',
                      content: JSON.stringify(sample.accented ?? sample.input),
                    },
                  ],
                  response_format: {
                    type: 'json_schema',
                    json_schema: {
                      name: 'symptom_intake',
                      strict: true,
                      schema,
                    },
                  },
                  max_completion_tokens: 768,
                  reasoning_effort: 'low',
                  temperature: 0,
                }
              : {
                  systemInstruction: { parts: [{ text: systemInstruction }] },
                  contents: [
                    {
                      role: 'user',
                      parts: [{ text: JSON.stringify(sample.input) }],
                    },
                  ],
                  generationConfig: {
                    responseMimeType: 'application/json',
                    responseJsonSchema: schema,
                    maxOutputTokens: 768,
                    temperature: 0,
                  },
                },
          ),
        },
      );
      if (response.status === 429)
        throw new AiError('AI_SUMMARY_RATE_LIMIT', 429);
      if ([401, 403, 404].includes(response.status))
        throw new AiError('AI_SUMMARY_MODEL_DENIED', 503);
      if (!response.ok) throw new AiError('AI_SUMMARY_UNAVAILABLE', 503);
      const record = (v: unknown): v is Record<string, unknown> =>
        !!v && typeof v === 'object' && !Array.isArray(v);
      try {
        const envelope: unknown = await response.json();
        if (!record(envelope)) throw Error();
        let content: unknown;
        if (groq) {
          const choice: unknown = Array.isArray(envelope.choices)
            ? envelope.choices[0]
            : undefined;
          if (!record(choice) || !record(choice.message)) throw Error();
          if (envelope.model !== model || choice?.finish_reason !== 'stop')
            throw Error();
          content = choice.message?.content;
        } else {
          const candidate: unknown = Array.isArray(envelope.candidates)
            ? envelope.candidates[0]
            : undefined;
          if (
            !record(candidate) ||
            !record(candidate.content) ||
            !Array.isArray(candidate.content.parts)
          )
            throw Error();
          const parts = candidate.content.parts.filter(
            (part: unknown): part is Record<string, unknown> => {
              if (!record(part)) throw Error();
              return !part.thought;
            },
          );
          if (candidate?.finishReason !== 'STOP' || parts?.length !== 1)
            throw Error();
          content = parts[0].text;
        }
        if (typeof content !== 'string' || content.length > 6000) throw Error();
        const output: unknown = JSON.parse(content);
        if (
          !record(output) ||
          Object.keys(output).sort().join() !== [...fields].sort().join()
        )
          throw Error();
        for (const field of fields) {
          const value = output[field];
          if (
            value !== null &&
            (typeof value !== 'string' ||
              !value.trim() ||
              value.length > (field === 'onset' ? 500 : 2000))
          )
            throw Error();
          // Closed catalog: require an exact approved transcription rather than
          // guessing whether a paraphrase changed a negation or timing.
          if (
            (typeof value === 'string' ? value.normalize('NFC') : value) !==
            (sample.accented ?? sample.input)[field]
          )
            throw Error();
        }
        if (
          typeof output.symptoms !== 'string' ||
          (output.onset !== null && typeof output.onset !== 'string') ||
          (output.progression !== null &&
            typeof output.progression !== 'string')
        )
          throw Error();
        return {
          output: {
            symptoms: output.symptoms,
            onset: output.onset,
            progression: output.progression,
          },
          model:
            !groq &&
            typeof envelope.modelVersion === 'string' &&
            /^gemini-[a-z0-9.-]{1,90}$/.test(envelope.modelVersion)
              ? envelope.modelVersion
              : model,
          elapsedMs: Math.round(performance.now() - started),
        };
      } catch {
        if (signal.aborted) throw new AiError('AI_SUMMARY_TIMEOUT', 503);
        throw new AiError('AI_SUMMARY_INVALID_OUTPUT', 503);
      }
    } catch (error) {
      if (error instanceof AiError) throw error;
      throw new AiError(
        signal.aborted ? 'AI_SUMMARY_TIMEOUT' : 'AI_SUMMARY_UNAVAILABLE',
        503,
      );
    } finally {
      this.active = false;
    }
  }
}
