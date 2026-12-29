import { connect } from 'node:net';
import { createHash, randomUUID } from 'node:crypto';
import { demoTransport } from '../auth/demo-transport';
import { AiError } from './ai-inference';

export const workerPort = 18465;
export const digestV3 =
  '0cc3ace906f6b02f0b4ad363928d4540fe702ef3485e719be24f0c7fea778cdc';
export const versionV3 = 'finetune-v3-best-epoch3';
// Nhận diện môi trường nghiên cứu theo cấu hình đầy đủ, mặc định không có quyền chạy.
export function demoScope(env: NodeJS.ProcessEnv = process.env) {
  const db = env.DB_NAME;
  if (
    env.MEDAI_SKIN_DEMO !== 'v3' ||
    env.API_HOST !== '0.0.0.0' ||
    !demoTransport(db, env)
  )
    return null;
  if (db === 'smart_healthcare_auth_test_20261228_111501') return 'medai65test';
  if (db === 'smart_healthcare_auth_test_20261228_111502') return 'medai65quy';
  if (db === 'smart_healthcare_auth_test_20261228_185400') return 'medai54qa';
  if (db === 'smart_healthcare_auth_test_20261228_193555') return 'medai55qa';
  if (db === 'smart_healthcare_auth_test_20261229_032356') return 'medai56qa';
  if (db === 'smart_healthcare_auth_test_20261229_204734') return 'medai64qa';
  return null;
}
export function usesChatConsent(scope = demoScope()) {
  return (
    scope === 'medai55qa' || scope === 'medai56qa' || scope === 'medai64qa'
  );
}
export type Inference = {
  id: string;
  scores: [number, number];
  consistent: boolean;
  sha: string;
  digest: string;
  preview?: string;
  error?: string;
};
export function validScores(scores: unknown): scores is [number, number] {
  return (
    Array.isArray(scores) &&
    scores.length === 2 &&
    scores.every(
      (s) => typeof s === 'number' && Number.isFinite(s) && s >= 0 && s <= 1,
    ) &&
    Math.abs(Number(scores[0]) + Number(scores[1]) - 1) < 1e-5
  );
}
let busy = false;
// Chỉ nhận phản hồi khớp giao thức worker cục bộ và phiên bản đã chốt.
export async function inferLocal(data: Buffer | string): Promise<Inference> {
  if (!demoScope()) throw new AiError('AI_UNAVAILABLE', 503);
  if (busy) throw new AiError('AI_BUSY', 429);
  busy = true;
  try {
    const id = randomUUID();
    const request =
      typeof data === 'string'
        ? { id, sample: data }
        : { id, jpeg: data.toString('base64') };
    const response = await new Promise<string>((resolve, reject) => {
      const sock = connect(workerPort, '127.0.0.1', () =>
        sock.write(JSON.stringify(request) + '\n'),
      );
      let text = '';
      sock
        .setEncoding('utf8')
        .setTimeout(9000, () => sock.destroy(new Error('Timeout')));
      sock.on('data', (chunk) => {
        text += String(chunk);
        if (text.length > 65536) sock.destroy(new Error('Oversized response'));
      });
      sock.on('error', reject);
      sock.on('close', () => resolve(text.trim()));
    });
    if (response === 'BUSY') throw new AiError('AI_BUSY', 429);
    const obj = JSON.parse(response) as Inference;
    if (obj.id !== id) throw Error();
    if (obj.error === 'QUALITY') throw new AiError('IMAGE_QUALITY', 422);
    if (
      obj.sha !== digestV3 ||
      typeof obj.consistent !== 'boolean' ||
      !validScores(obj.scores)
    )
      throw Error();
    if (
      Buffer.isBuffer(data) &&
      obj.digest !== createHash('sha256').update(data).digest('hex')
    )
      throw Error();
    return obj;
  } catch (e) {
    if (e instanceof AiError) throw e;
    throw new AiError('AI_UNAVAILABLE', 503);
  } finally {
    busy = false;
  }
}
