import { Injectable, HttpException } from '@nestjs/common';
import { SymptomSummaryDto } from './ai.dto';
import { summaryPolicy } from './summary-policy';
export type AiInput = {
  kind: 'TEXT' | 'IMAGE';
  text: string;
  image?: Buffer;
  context: { text: string; output?: AiOutput | null }[];
};
export interface AiOutput {
  summary: string;
  findings: string[];
  missingInformation: string[];
  limitations: string[];
  labels: {
    label: string;
    score: number;
    scoreKind: 'model_score' | 'logit';
  }[];
  source: string;
  modelVersion: string;
}
export class AiUnavailable extends Error {}
export function symptomSummaryFields(input: SymptomSummaryDto) {
  return {
    symptoms: input.symptoms.trim(),
    onset: input.onset?.trim() || null,
    progression: input.progression?.trim() || null,
  };
}

/** Structured demo output only. The legacy text and image inference remain blocked. */
@Injectable()
export class AiInference {
  capabilities() {
    return {
      text: false,
      image: false,
      status: 'BLOCKED',
      reason: 'NO_VALIDATED_MODEL',
      source: null,
      modelVersion: null,
    };
  }
  evaluate(input: AiInput): Promise<AiOutput> {
    void input;
    return Promise.reject(
      new AiUnavailable('No validated local model or approved provider'),
    );
  }

  symptomSummaryMode(database: unknown) {
    return summaryPolicy(database).mode;
  }

  previewSymptomSummary(input: SymptomSummaryDto, database: unknown) {
    const mode = this.symptomSummaryMode(database);
    if (mode !== 'MOCK') throw new AiError('AI_SUMMARY_UNAVAILABLE', 503);
    return { ...symptomSummaryFields(input), mode };
  }
}
export function validateAiOutput(raw: unknown): AiOutput {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw))
    throw Error('Invalid AI output');
  const value: Record<string, unknown> = Object.fromEntries(
    Object.entries(raw),
  );
  if (
    !value ||
    typeof value.source !== 'string' ||
    !value.source.trim() ||
    value.source.length > 200 ||
    typeof value.modelVersion !== 'string' ||
    !value.modelVersion.trim() ||
    value.modelVersion.length > 200 ||
    typeof value.summary !== 'string' ||
    !value.summary.trim() ||
    value.summary.length > 10000
  )
    throw Error('Invalid AI output');
  const list = (v: unknown): v is string[] =>
    Array.isArray(v) &&
    v.length <= 50 &&
    v.every((s: unknown) => typeof s === 'string' && s.length <= 10000);
  if (
    !list(value.findings) ||
    !list(value.missingInformation) ||
    !list(value.limitations)
  )
    throw Error('Invalid AI output');
  if (!Array.isArray(value.labels) || value.labels.length > 50)
    throw Error('Invalid AI scores');
  const labels: AiOutput['labels'] = value.labels.map((v: unknown) => {
    if (
      !v ||
      typeof v !== 'object' ||
      !('label' in v) ||
      typeof v.label !== 'string' ||
      !v.label.trim() ||
      v.label.length > 200 ||
      !('score' in v) ||
      typeof v.score !== 'number' ||
      !Number.isFinite(v.score) ||
      !('scoreKind' in v) ||
      (v.scoreKind !== 'model_score' && v.scoreKind !== 'logit')
    )
      throw Error('Invalid AI scores');
    return { label: v.label, score: v.score, scoreKind: v.scoreKind };
  });
  return {
    summary: value.summary,
    findings: value.findings,
    missingInformation: value.missingInformation,
    limitations: value.limitations,
    labels,
    source: value.source,
    modelVersion: value.modelVersion,
  };
}
export class AiError extends HttpException {
  constructor(code: string, status = 400) {
    super({ statusCode: status, code }, status);
  }
}
