import { AiError, symptomSummaryFields } from './ai-inference';
import { geminiCases } from './gemini-summary';
import type { SymptomSummaryDto } from './ai.dto';

type Fields = ReturnType<typeof symptomSummaryFields>;
const names = ['symptoms', 'onset', 'progression'] as const;

// Keep the whole sentence and its source. Flags are literal cues, not clinical findings.
export function summaryEvidence(input: Fields) {
  const evidence: { field: string; text: string; tags: string[] }[] = [];
  for (const field of names) {
    const value = input[field];
    if (!value) continue;
    for (const text of value.split(/(?<=[.!?])\s+|\n+/u)) {
      const plain = text
        .toLowerCase()
        .normalize('NFD')
        .replace(/\p{M}/gu, '')
        .replaceAll('đ', 'd');
      const tags: string[] = [];
      if (
        /\b(khong(?! chac\b| nho\b| ro\b)|chua(?! ro\b)|chang|phu nhan)\b/.test(
          plain,
        )
      )
        tags.push('negationCue');
      if (/\b(kem|dong thoi|ngoai ra)\b/.test(plain))
        tags.push('associatedCue');
      if (/\b(da|dang|tung) (uong|dung|boi|tiem)\b/.test(plain))
        tags.push('medicationCue');
      if (
        /\b(chua ro|khong ro|khong chac|khong nho|hinh nhu|co le|mau thuan)\b/.test(
          plain,
        )
      )
        tags.push('uncertaintyCue');
      if (tags.length) evidence.push({ field, text, tags });
    }
  }
  return evidence;
}

export function validateFields(value: unknown): Fields {
  if (
    !value ||
    typeof value !== 'object' ||
    Object.keys(value).sort().join() !== 'onset,progression,symptoms'
  )
    throw new AiError('AI_SUMMARY_INVALID_OUTPUT', 409);
  const fields = value as Fields;
  for (const name of names) {
    const text = fields[name];
    if (name !== 'symptoms' && text === null) continue;
    if (
      typeof text !== 'string' ||
      !text.trim() ||
      text.trim() !== text ||
      text.includes('\0') ||
      Array.from(text).length > (name === 'onset' ? 500 : 2000)
    )
      throw new AiError('AI_SUMMARY_INVALID_OUTPUT', 409);
  }
  return symptomSummaryFields(fields);
}

export function verifyTranscription(
  input: Fields,
  output: Fields,
  mode: unknown,
) {
  const same = (a: Fields, b: SymptomSummaryDto) =>
    names.every((k) => a[k]?.normalize('NFC') === b[k]?.normalize('NFC'));
  if (mode === 'MOCK' && same(input, output)) return;
  if (
    (mode === 'GROQ' || mode === 'GEMINI') &&
    Object.values(geminiCases).some(
      (c) =>
        same(input, c.input) &&
        same(output, 'accented' in c ? c.accented : c.input),
    )
  )
    return;
  throw new AiError('AI_SUMMARY_STALE', 409);
}
