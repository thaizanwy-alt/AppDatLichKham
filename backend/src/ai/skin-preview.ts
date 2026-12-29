import { createHash, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { EntityManager } from 'typeorm';
import { storageDirectory } from '../database/storage.config';
import { AiError } from './ai-inference';
import {
  demoScope,
  usesChatConsent,
  digestV3,
  inferLocal,
  versionV3,
  validScores,
} from './skin-worker';

export const skinSource = 'skin-research-v3';
type Result = {
  scores: [number, number];
  consistent: boolean;
  version: string;
  researchOnly: true;
};
type Entry = {
  patientId: number;
  hash: string;
  expires: number;
  result: Result;
  session?: string;
};
const previews = new Map<string, Entry>();
const ttl = 60 * 60 * 1000;
let preparing = false;
const recent = new Map<number, number[]>();

// No image is kept here. A reference lives only in this demo process until expiry.
// Giới hạn lượt gọi và chỉ cấp tham chiếu có thời hạn cho kết quả nghiên cứu.
export async function previewSkin(
  patientId: number,
  normalize: () => Promise<Buffer>,
  session?: string,
) {
  const scope = demoScope();
  if (!scope || ((scope === 'medai54qa' || usesChatConsent(scope)) && !session))
    throw new AiError('AI_UNAVAILABLE', 503);
  const now = Date.now();
  const attempts = (recent.get(patientId) ?? []).filter((t) => now - t < 60000);
  if (preparing || attempts.length >= 8) throw new AiError('AI_BUSY', 429);
  recent.set(patientId, [...attempts, now]);
  preparing = true;
  try {
    for (const [key, value] of previews)
      if (value.expires <= now) previews.delete(key);
    const data = await normalize();
    const output = await inferLocal(data);
    const result: Result = {
      scores: output.scores,
      consistent: output.consistent,
      version: versionV3,
      researchOnly: true,
    };
    const ref = randomUUID();
    if (previews.size >= 256) throw new AiError('AI_BUSY', 429);
    previews.set(ref, {
      patientId,
      session,
      hash: output.digest,
      expires: now + ttl,
      result,
    });
    return { ref, ...result };
  } finally {
    preparing = false;
  }
}

export function expirePreview(ref?: string) {
  if (ref) previews.delete(ref);
}
export function refreshPreview(
  ref: string,
  session: string,
  patientId: number,
  bytes: Buffer,
) {
  const e = verifiedPreview(ref, patientId, bytes, session);
  previews.delete(ref);
  const next = randomUUID();
  previews.set(next, e);
  return { ref: next, ...e.result };
}
export function sessionKey(token?: string) {
  return token ? createHash('sha256').update(token).digest('hex') : undefined;
}
function invalid(): never {
  throw new AiError('SKIN_RESULT_INVALID', 409);
}

export function verifiedPreview(
  ref: string,
  patientId: number,
  image: Buffer,
  session?: string,
) {
  const entry = previews.get(ref);
  if (
    !demoScope() ||
    !entry ||
    entry.patientId !== patientId ||
    (entry.session && entry.session !== session) ||
    entry.expires <= Date.now() ||
    entry.hash !== createHash('sha256').update(image).digest('hex')
  )
    invalid();
  return entry;
}

// Called in the booking transaction after the image ownership check and insert.
// Keep the TEXT slot independent, and never create this record on preview alone.
// Đối chiếu tham chiếu và ảnh trong giao dịch trước khi gắn vào lịch.
export async function attachSkin(
  m: EntityManager,
  booking: number,
  patientId: number,
  imageId: string | undefined,
  ref: string,
  session?: string,
  consent?: {
    chat: string;
    revision: number;
    summaryId?: number;
    sourceVersion?: string;
  },
) {
  if (
    !imageId ||
    !demoScope() ||
    m.connection.options.database !== process.env.DB_NAME
  )
    invalid();
  const path = join(
    storageDirectory(process.env.DB_NAME!, 'ai-images'),
    imageId + '.jpg',
  );
  const image = await readFile(path).catch(invalid);
  const { hash, result } = verifiedPreview(ref, patientId, image, session);
  // BookingService already holds the serialized booking transaction lock.
  // Reject reuse even after changing the target doctor, slot or upload ID.
  if (usesChatConsent()) {
    if (
      !consent ||
      (
        await m.query<unknown[]>(
          "SELECT 1 FROM ai_assessment WHERE source=$1 AND input->>'ref'=$2 LIMIT 1",
          [skinSource, ref],
        )
      ).length
    )
      invalid();
    verifiedPreview(ref, patientId, image, session);
  }
  const input = {
    ...(consent
      ? {
          revision: consent.revision,
          chatDigest: createHash('sha256').update(consent.chat).digest('hex'),
          summaryId: consent.summaryId,
          sourceVersion: consent.sourceVersion,
        }
      : {}),
    booking,
    imageId,
    ref,
    digest: hash,
    checkpointSha256: digestV3,
    purpose: skinSource,
  };
  await m.query(
    `WITH conversation AS (
    INSERT INTO ai_conversation ("patientId",title,"hiddenAt")
    VALUES ($1,'Ảnh nghiên cứu đính kèm',CURRENT_TIMESTAMP) RETURNING id
  ), message AS (
    INSERT INTO ai_message ("conversationId","patientId","requestKey","payloadHash",text,"imageId")
    SELECT id,$1,$2,$3,'Bệnh nhân chọn gửi kết quả so sánh hai nhóm',$4 FROM conversation
    RETURNING id,"conversationId"
  ) INSERT INTO ai_assessment ("messageId","patientId","conversationId",kind,input,status,output,source,"modelVersion","completedAt")
    SELECT id,$1,"conversationId",'IMAGE',$5::jsonb,'SUCCEEDED',$6::jsonb,$7,$8,CURRENT_TIMESTAMP FROM message`,
    [
      patientId,
      randomUUID().replaceAll('-', ''),
      hash,
      imageId,
      JSON.stringify(input),
      JSON.stringify(result),
      skinSource,
      versionV3,
    ],
  );
}

export async function attachedSkin(
  m: EntityManager,
  row: { id: number; patientId: number; patientImageId?: string | null },
) {
  if (!row.patientImageId) return null;
  const [saved] = await m.query<{ ref: string; output: Result }[]>(
    `SELECT input->>'ref' AS ref,output FROM ai_assessment
    WHERE "patientId"=$1 AND kind='IMAGE' AND source=$2 AND status='SUCCEEDED'
    AND input->>'booking'=$3 AND input->>'imageId'=$4 AND "modelVersion"=$5 AND input->>'checkpointSha256'=$6`,
    [
      row.patientId,
      skinSource,
      String(row.id),
      row.patientImageId,
      versionV3,
      digestV3,
    ],
  );
  if (!saved) return null;
  if (
    !validScores(saved.output.scores) ||
    saved.output.version !== versionV3 ||
    typeof saved.output.consistent !== 'boolean' ||
    saved.output.researchOnly !== true
  )
    invalid();
  return saved;
}
