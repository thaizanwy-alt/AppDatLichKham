import { storageDirectory } from '../database/storage.config';
import { skinSource } from './skin-preview';
import { Injectable, NotFoundException } from '@nestjs/common';
import { DataSource, EntityManager } from 'typeorm';
import { createHash, randomUUID } from 'node:crypto';
import { mkdir, readFile, writeFile, unlink } from 'node:fs/promises';
import { join } from 'node:path';
import sharp from 'sharp';
import { Principal } from '../auth/access';
import {
  AiInference,
  AiUnavailable,
  AiError,
  validateAiOutput,
  symptomSummaryFields,
} from './ai-inference';
import { AiMessageDto, SymptomSummaryDto } from './ai.dto';
import {
  summaryEvidence,
  validateFields,
  verifyTranscription,
} from './summary-evidence';
import { summaryPolicy } from './summary-policy';
import { GeminiSummary, geminiCases } from './gemini-summary';
import type { GeminiCaseId } from './gemini-summary';
export const AI_IMAGE_LIMIT = 5 * 1024 * 1024;
const symptomPurpose = 'PATIENT_CONFIRMED_SYMPTOMS';
const symptomSource = 'patient-confirmed';
const previewSource = 'server-symptom-summary';
const discardedSummary = 'Tóm tắt triệu chứng đã hết hiệu lực';

export function confirmedSymptoms(
  report: {
    kind?: string;
    source?: string | null;
    input?: unknown;
    output?: unknown;
  } | null,
) {
  if (report?.kind !== 'TEXT') return null;
  const { input, output, source } = report;
  if (
    !input ||
    typeof input !== 'object' ||
    !('purpose' in input) ||
    input.purpose !== symptomPurpose
  )
    return null;
  const value =
    source === previewSource ? output : source === symptomSource ? input : null;
  if (!value || typeof value !== 'object' || !('fields' in value)) return null;
  const fields = value.fields;
  if (
    !fields ||
    typeof fields !== 'object' ||
    !('symptoms' in fields) ||
    typeof fields.symptoms !== 'string'
  )
    return null;
  const onset = 'onset' in fields ? fields.onset : null;
  const progression = 'progression' in fields ? fields.progression : null;
  if (
    (onset != null && typeof onset !== 'string') ||
    (progression != null && typeof progression !== 'string')
  )
    return null;
  return symptomSummaryFields({
    symptoms: fields.symptoms,
    onset: onset ?? undefined,
    progression: progression ?? undefined,
  });
}

// Lưu bản tạo từ nguồn đã khai để bước đặt lịch chỉ cần truyền tham chiếu.
export async function saveSummaryResult(
  m: EntityManager,
  patientId: number,
  input: SymptomSummaryDto,
  output: SymptomSummaryDto & { mode?: string; model?: string },
) {
  const fields = symptomSummaryFields(input);
  if (!fields.symptoms) throw new AiError('AI_SUMMARY_EMPTY');
  const transcription = validateFields(symptomSummaryFields(output));
  verifyTranscription(validateFields(fields), transcription, output.mode);
  const evidence = summaryEvidence(fields);
  const payload = JSON.stringify({ purpose: symptomPurpose, fields });
  const sourceVersion = createHash('sha256').update(payload).digest('hex');
  const [row] = await m.query<AiKey[]>(
    `WITH conversation AS (
    INSERT INTO ai_conversation ("patientId",title,"hiddenAt")
    VALUES ($1,'Bản xem trước triệu chứng',CURRENT_TIMESTAMP) RETURNING id
  ), message AS (
    INSERT INTO ai_message ("conversationId","patientId","requestKey","payloadHash",text)
    SELECT id,$1,$2,$3,'Bản tóm tắt do máy chủ tạo' FROM conversation
    RETURNING id,"conversationId"
  ) INSERT INTO ai_assessment ("messageId","patientId","conversationId",kind,input,status,output,source,"modelVersion","completedAt")
    SELECT id,$1,"conversationId",'TEXT',$4::jsonb,'SUCCEEDED',$5::jsonb,$6,$7,CURRENT_TIMESTAMP FROM message
    RETURNING id`,
    [
      patientId,
      randomUUID().replaceAll('-', ''),
      sourceVersion,
      payload,
      JSON.stringify({
        fields: transcription,
        evidence,
        sourceVersion,
        mode: output.mode,
      }),
      previewSource,
      output.model ?? 'intake-v2',
    ],
  );
  return { resultId: row.id, sourceVersion, evidence };
}

// Kiểm bệnh nhân và phiên bản nguồn khi dùng lại tóm tắt đã xác nhận.
export async function requireSummaryResult(
  m: EntityManager,
  patientId: number,
  id: number,
  sourceVersion: string,
) {
  const [row] = await m.query<StoredResult[]>(
    'SELECT status,input,output,"conversationId" FROM ai_assessment WHERE id=$1 AND "patientId"=$2 AND source=$3 AND kind=\'TEXT\' FOR UPDATE',
    [id, patientId, previewSource],
  );
  if (!row) throw new NotFoundException();
  const [draft] = await m.query<{ title: string }[]>(
    'SELECT title FROM ai_conversation WHERE id=$1 AND "patientId"=$2',
    [row.conversationId, patientId],
  );
  if (
    row.status !== 'SUCCEEDED' ||
    !draft ||
    draft.title === discardedSummary ||
    row.input?.purpose !== symptomPurpose ||
    row.output?.sourceVersion !== sourceVersion
  ) {
    throw new AiError('AI_SUMMARY_STALE', 409);
  }
  const fields = validateFields(row.input.fields);
  const digest = createHash('sha256')
    .update(JSON.stringify({ purpose: symptomPurpose, fields }))
    .digest('hex');
  if (digest !== sourceVersion) throw new AiError('AI_SUMMARY_STALE', 409);
  verifyTranscription(
    fields,
    validateFields(row.output.fields),
    row.output.mode,
  );
}
export async function normalizeAiImage(bytes?: Buffer) {
  if (!bytes?.length) throw new AiError('AI_IMAGE_INVALID');
  if (bytes.length > AI_IMAGE_LIMIT)
    throw new AiError('AI_IMAGE_TOO_LARGE', 413);
  const format = bytes
    .subarray(0, 8)
    .equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
    ? 'png'
    : bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
      ? 'jpeg'
      : bytes.toString('ascii', 0, 4) === 'RIFF' &&
          bytes.toString('ascii', 8, 12) === 'WEBP'
        ? 'webp'
        : null;
  if (!format) throw new AiError('AI_IMAGE_FORMAT', 415);
  try {
    const image = sharp(bytes, {
        limitInputPixels: 16000000,
        failOn: 'error',
      }),
      meta = await image.metadata();
    if (
      meta.format !== format ||
      !meta.width ||
      !meta.height ||
      (meta.pages ?? 1) !== 1
    )
      throw Error();
    return await image
      .rotate()
      .resize(2048, 2048, { fit: 'inside', withoutEnlargement: true })
      .flatten({ background: '#ffffff' })
      .jpeg({ quality: 90 })
      .toBuffer({ resolveWithObject: true });
  } catch {
    throw new AiError('AI_IMAGE_INVALID');
  }
}
export async function assertAiAttachment(
  m: EntityManager,
  id: number,
  patientId: number,
) {
  const [row] = await m.query<StoredAssessment[]>(
    'SELECT id,status,kind,source,input,output FROM ai_assessment WHERE id=$1 AND "patientId"=$2 FOR SHARE',
    [id, patientId],
  );
  if (!row || row.source === skinSource || confirmedSymptoms(row))
    throw new NotFoundException();
  if (row.status !== 'SUCCEEDED') throw new AiError('AI_NOT_SUCCESSFUL', 409);
  return row;
}
type AiKey = { id: number };
type Conversation = AiKey & { title: string; createdAt: Date };
type StoredResult = {
  status: string;
  input: { purpose?: string; fields?: unknown } | null;
  output: { sourceVersion?: string; fields?: unknown; mode?: string } | null;
  conversationId: number;
};
type StoredAssessment = AiKey & {
  status: string;
  kind: string;
  source: string | null;
  input: unknown;
  output: unknown;
  patientId?: number;
  modelVersion?: string | null;
};
type StoredMessage = AiKey & {
  text: string;
  imageId: string | null;
  createdAt: Date;
  assessmentId: number;
  status: string;
  output: unknown;
  source: string | null;
  modelVersion: string | null;
  errorCode: string | null;
  completedAt: Date | null;
};
@Injectable()
export class AiService {
  private readonly externalSummary = new GeminiSummary();
  private readonly root: string;
  private uploads = 0;
  constructor(
    private readonly db: DataSource,
    private readonly inference: AiInference,
  ) {
    const name = String(db.options.database);
    if (!/^[A-Za-z0-9_]+$/.test(name)) throw Error('Invalid AI database scope');
    this.root = storageDirectory(name, 'ai-images');
  }
  async capabilities(patientId: number) {
    let sampleMode = 'UNAVAILABLE';
    if (this.summarySampleProvider()) {
      try {
        sampleMode = await this.requireSummaryDemoPatient(patientId);
      } catch (error) {
        if (!(error instanceof NotFoundException)) throw error;
      }
    }
    return {
      ...this.inference.capabilities(),
      symptomSummary: {
        mode: this.inference.symptomSummaryMode(this.db.options.database),
        sampleMode,
      },
    };
  }
  // Tách xem trước từ lời khai khỏi việc gắn kết quả vào lịch.
  async previewSymptomSummary(patientId: number, dto: SymptomSummaryDto) {
    const output = this.inference.previewSymptomSummary(
      dto,
      this.db.options.database,
    );
    const reference = await this.db.transaction((m) =>
      saveSummaryResult(m, patientId, dto, output),
    );
    return { ...output, ...reference };
  }
  private summarySampleProvider() {
    const policy = summaryPolicy(this.db.options.database);
    return policy.sampleMode === 'UNAVAILABLE' ? null : policy.sampleMode;
  }

  private async requireSummaryDemoPatient(patientId: number) {
    const provider = this.summarySampleProvider();
    if (!provider) throw new NotFoundException();
    const ids = (process.env[`AI_TEXT_${provider}_DEMO_PATIENT_IDS`] ?? '')
      .split(',')
      .map((value) => value.trim())
      .filter((value) => /^[1-9]\d*$/.test(value));
    if (
      !ids.includes(String(patientId)) ||
      !(
        await this.db.query<unknown[]>(
          `SELECT 1 FROM auth_account WHERE "patientId"=$1
        AND role='PATIENT' AND active AND login ~ '^bk_[a-f0-9]{10}_p[0-9]+$'`,
          [patientId],
        )
      ).length
    ) {
      throw new NotFoundException();
    }
    return provider;
  }

  async symptomSummaryCases(patientId: number) {
    await this.requireSummaryDemoPatient(patientId);
    return Object.entries(geminiCases).map(([id, sample]) => ({
      id,
      label: sample.label,
      ...sample.input,
    }));
  }

  // Chỉ dùng nội dung danh mục được phép của máy chủ cho ca thử nhà cung cấp.
  async previewSummaryCase(
    patientId: number,
    caseId: string,
    consentProvider: 'GROQ' | 'GEMINI',
  ) {
    const provider = await this.requireSummaryDemoPatient(patientId);
    const policy = summaryPolicy(this.db.options.database);
    if (
      provider !== consentProvider ||
      policy.sampleMode !== provider ||
      !('model' in policy)
    )
      throw new AiError('AI_SUMMARY_CONSENT_REQUIRED');
    if (!Object.hasOwn(geminiCases, caseId)) throw new NotFoundException();
    const id = caseId as GeminiCaseId;
    const { output, model, elapsedMs } = await this.externalSummary.run(
      id,
      patientId,
      process.env[`${provider}_API_KEY`]?.trim() ?? '',
      policy.model,
      provider,
    );
    const result = { ...output, mode: provider, model };
    const reference = await this.db.transaction((m) =>
      saveSummaryResult(m, patientId, geminiCases[id].input, result),
    );
    return { ...result, ...reference, elapsedMs };
  }
  // Vô hiệu bản xem trước của chính chủ khi thay lời khai.
  async discardSummaryResult(patientId: number, id: number) {
    await this.db.transaction(async (m) => {
      const [row] = await m.query<(AiKey & { conversationId: number })[]>(
        'SELECT id,"conversationId" FROM ai_assessment WHERE id=$1 AND "patientId"=$2 AND source=$3 FOR UPDATE',
        [id, patientId, previewSource],
      );
      if (!row) throw new NotFoundException();
      // A linked result is immutable and remains available to the assigned doctor.
      await m.query(
        `UPDATE ai_conversation SET title=$3 WHERE id=$1
        AND NOT EXISTS (SELECT 1 FROM appointment WHERE "aiAssessmentId"=$2)`,
        [row.conversationId, id, discardedSummary],
      );
    });
  }
  async list(patientId: number) {
    return this.db.query<Conversation[]>(
      'SELECT id,title,"createdAt" FROM ai_conversation WHERE "patientId"=$1 AND "hiddenAt" IS NULL ORDER BY id DESC LIMIT 100',
      [patientId],
    );
  }
  async create(patientId: number, title: string) {
    if (!title.trim()) throw new AiError('AI_EMPTY');
    const [r] = await this.db.query<Conversation[]>(
      'INSERT INTO ai_conversation("patientId",title) VALUES($1,$2) RETURNING id,title,"createdAt"',
      [patientId, title.trim()],
    );
    return r;
  }
  private async conversation(m: EntityManager, id: number, patientId: number) {
    const [r] = await m.query<Conversation[]>(
      'SELECT id,title,"createdAt" FROM ai_conversation WHERE id=$1 AND "patientId"=$2 AND "hiddenAt" IS NULL FOR UPDATE',
      [id, patientId],
    );
    if (!r) throw new NotFoundException();
    return r;
  }
  async read(id: number, patientId: number) {
    return this.db.transaction(async (m) => {
      const r = await this.conversation(m, id, patientId);
      return {
        ...r,
        messages: await m.query<StoredMessage[]>(
          `SELECT m.id,m.text,m."imageId",m."createdAt",a.id AS "assessmentId",a.status,a.output,a.source,a."modelVersion",a."errorCode",a."completedAt" FROM ai_message m JOIN ai_assessment a ON a."messageId"=m.id WHERE m."conversationId"=$1 AND m."patientId"=$2 ORDER BY m.id`,
          [id, patientId],
        ),
      };
    });
  }
  async hide(id: number, patientId: number) {
    return this.db.transaction(async (m) => {
      await this.conversation(m, id, patientId);
      await m.query(
        'UPDATE ai_conversation SET "hiddenAt"=CURRENT_TIMESTAMP WHERE id=$1',
        [id],
      );
      return { hidden: true };
    });
  }
  // Kiểm hội thoại thuộc bệnh nhân trước khi ghi tin và yêu cầu xử lý.
  async send(id: number, patientId: number, dto: AiMessageDto) {
    const text = dto.text.trim();
    if (!text) throw new AiError('AI_EMPTY');
    const hash = createHash('sha256')
      .update(JSON.stringify([text, dto.imageId ?? null]))
      .digest('hex');
    const pending = await this.db.transaction(async (m) => {
      await this.conversation(m, id, patientId);
      await m.query(
        `UPDATE ai_assessment SET status='FAILED',"errorCode"='PROCESSING_INTERRUPTED',"completedAt"=CURRENT_TIMESTAMP WHERE "conversationId"=$1 AND status='PROCESSING' AND "createdAt"<CURRENT_TIMESTAMP-interval '1 minute'`,
        [id],
      );
      const [old] = await m.query<(AiKey & { payloadHash: string })[]>(
        'SELECT "payloadHash",id FROM ai_message WHERE "conversationId"=$1 AND "requestKey"=$2',
        [id, dto.requestKey],
      );
      if (old) {
        if (old.payloadHash !== hash)
          throw new AiError('AI_REQUEST_REUSED', 409);
        return { replay: true, messageId: old.id };
      }
      if (
        (
          await m.query<unknown[]>(
            `SELECT 1 FROM ai_assessment WHERE "conversationId"=$1 AND status='PROCESSING'`,
            [id],
          )
        ).length
      )
        throw new AiError('AI_BUSY', 409);
      if (
        dto.imageId &&
        !(
          await m.query<unknown[]>(
            'SELECT 1 FROM ai_image WHERE id=$1 AND "patientId"=$2',
            [dto.imageId, patientId],
          )
        ).length
      )
        throw new NotFoundException();
      const [message] = await m.query<AiKey[]>(
        'INSERT INTO ai_message("conversationId","patientId","requestKey","payloadHash",text,"imageId") VALUES($1,$2,$3,$4,$5,$6) RETURNING id',
        [id, patientId, dto.requestKey, hash, text, dto.imageId ?? null],
      );
      const [assessment] = await m.query<AiKey[]>(
        `INSERT INTO ai_assessment("messageId","patientId","conversationId",kind,input,status) VALUES($1,$2,$3,$4,$5::jsonb,'PROCESSING') RETURNING id`,
        [
          message.id,
          patientId,
          id,
          dto.imageId ? 'IMAGE' : 'TEXT',
          JSON.stringify({ text, imageId: dto.imageId ?? null }),
        ],
      );
      return {
        replay: false,
        messageId: message.id,
        assessmentId: assessment.id,
      };
    });
    if (!pending.replay) {
      let status = 'SUCCEEDED',
        output: import('./ai-inference').AiOutput | null = null,
        errorCode: string | null = null;
      try {
        const context = await this.db.query<
          { text: string; output: import('./ai-inference').AiOutput | null }[]
        >(
          'SELECT m.text,a.output FROM ai_message m JOIN ai_assessment a ON a."messageId"=m.id WHERE m."conversationId"=$1 AND m."patientId"=$2 AND m.id<$3 ORDER BY m.id DESC LIMIT 20',
          [id, patientId, pending.messageId],
        );
        output = validateAiOutput(
          await Promise.race([
            this.inference.evaluate({
              kind: dto.imageId ? 'IMAGE' : 'TEXT',
              text,
              image: dto.imageId
                ? await this.image(dto.imageId, {
                    role: 'PATIENT',
                    patientId,
                  } as Principal)
                : undefined,
              context: context.reverse(),
            }),
            new Promise<never>((_, reject) => {
              const t = setTimeout(() => reject(new Error('timeout')), 30000);
              t.unref();
            }),
          ]),
        );
      } catch (e) {
        status = e instanceof AiUnavailable ? 'BLOCKED' : 'FAILED';
        errorCode =
          e instanceof AiUnavailable
            ? 'NO_VALIDATED_MODEL'
            : 'INFERENCE_FAILED';
        output = null;
      }
      await this.db.query(
        `UPDATE ai_assessment SET status=$2,output=$3::jsonb,source=$4,"modelVersion"=$5,"errorCode"=$6,"completedAt"=CURRENT_TIMESTAMP WHERE id=$1 AND status='PROCESSING'`,
        [
          pending.assessmentId,
          status,
          output ? JSON.stringify(output) : null,
          output?.source ?? null,
          output?.modelVersion ?? null,
          errorCode,
        ],
      );
    }
    const [result] = await this.db.query<
      Pick<
        StoredMessage,
        | 'id'
        | 'status'
        | 'output'
        | 'source'
        | 'modelVersion'
        | 'errorCode'
        | 'completedAt'
      >[]
    >(
      'SELECT id,status,output,source,"modelVersion","errorCode","createdAt","completedAt" FROM ai_assessment WHERE "messageId"=$1 AND "patientId"=$2',
      [pending.messageId, patientId],
    );
    return result;
  }
  async report(id: number, user: Principal) {
    const [r] = await this.db.query<
      (StoredAssessment & {
        completedAt: Date | null;
        createdAt: Date;
        errorCode: string | null;
      })[]
    >(
      'SELECT id,"patientId",kind,input,status,output,source,"modelVersion","createdAt","completedAt","errorCode" FROM ai_assessment WHERE id=$1',
      [id],
    );
    if (
      !r ||
      r.source === previewSource ||
      r.source === skinSource ||
      confirmedSymptoms(r)
    )
      throw new NotFoundException();
    if (
      !(user.role === 'PATIENT' && user.patientId === r.patientId) &&
      !(
        user.role === 'DOCTOR' &&
        (
          await this.db.query<unknown[]>(
            'SELECT 1 FROM appointment WHERE "aiAssessmentId"=$1 AND "doctorId"=$2',
            [id, user.doctorId],
          )
        ).length
      )
    )
      throw new NotFoundException();
    const {
      id: reportId,
      kind,
      input,
      status,
      output,
      source,
      modelVersion,
      createdAt,
      completedAt,
      errorCode,
    } = r;
    const publicReport = {
      id: reportId,
      kind,
      input,
      status,
      output,
      source,
      modelVersion,
      createdAt,
      completedAt,
      errorCode,
    };
    return publicReport;
  }
  // Chuẩn hóa ảnh và lưu ở kho riêng, trả mã để người dùng quyết định đính kèm.
  async upload(patientId: number, bytes?: Buffer) {
    if (this.uploads >= 2) throw new AiError('AI_BUSY', 429);
    this.uploads++;
    let path: string | undefined;
    try {
      const { data, info } = await normalizeAiImage(bytes);
      const id = randomUUID();
      await mkdir(this.root, { recursive: true });
      path = join(this.root, id + '.jpg');
      await writeFile(path, data, { flag: 'wx' });
      await this.db.query(
        'INSERT INTO ai_image(id,"patientId",bytes,width,height) VALUES($1,$2,$3,$4,$5)',
        [id, patientId, data.length, info.width, info.height],
      );
      return { id, width: info.width, height: info.height };
    } catch (e) {
      if (path) await unlink(path).catch(() => {});
      throw e;
    } finally {
      this.uploads--;
    }
  }
  // Kiểm quyền chủ ảnh hoặc quan hệ phụ trách trước khi đọc tệp.
  async image(id: string, user: Principal) {
    if (
      !/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i.test(
        id,
      )
    )
      throw new NotFoundException();
    id = id.toLowerCase();
    const [r] = await this.db.query<{ patientId: number }[]>(
      'SELECT "patientId" FROM ai_image WHERE id=$1',
      [id],
    );
    if (!r) throw new NotFoundException();
    if (
      !(user.role === 'PATIENT' && user.patientId === r.patientId) &&
      !(
        user.role === 'DOCTOR' &&
        (
          await this.db.query<unknown[]>(
            // The legacy assessment path still works before the optional column is applied.
            `SELECT 1 FROM appointment ap
             LEFT JOIN ai_assessment a ON a.id=ap."aiAssessmentId" AND a."patientId"=ap."patientId"
             WHERE ap."doctorId"=$2 AND ap."patientId"=$3
               AND (to_jsonb(ap)->>'patientImageId'=$1 OR a.input->>'imageId'=$1)
             LIMIT 1`,
            [id, user.doctorId, r.patientId],
          )
        ).length
      )
    )
      throw new NotFoundException();
    try {
      return await readFile(join(this.root, id + '.jpg'));
    } catch {
      throw new NotFoundException();
    }
  }
}
