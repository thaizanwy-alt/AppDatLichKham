import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { connect } from 'node:net';
import sharp from 'sharp';
import { AiError } from './ai-inference';
import { demoScope, usesChatConsent, workerPort } from './skin-worker';
import {
  expirePreview,
  previewSkin,
  refreshPreview,
  sessionKey,
} from './skin-preview';
import {
  addMessage,
  alerts,
  alertFor,
  question,
  stopReason,
  Story,
} from './skin-intake';

const reference = [
  [
    'TC1',
    'bac400734797aa2e4b2e381ae5c682ed49e471f3c9cd290f890dfca6ed728d2a',
    'tay',
  ],
  [
    'TC2',
    'c80a9e11e17a4c94670809296038690813075cb3f34ba810e65f4695970c145c',
    'bung',
  ],
  [
    'PS1',
    '955a03532c083b8eea004e4a964be3b63d0162bc617dee91aa7871d6c67ba451',
    'tay',
  ],
  [
    'PS2',
    '78e02207bc2a89e827d8bdee655dc3221142721791033e87549cd507d39273de',
    'tay',
  ],
] as const;
const sha = (image: Buffer | string) =>
  createHash('sha256').update(image).digest('hex');
function guard() {
  if (demoScope() !== 'medai54qa' && !usesChatConsent())
    throw new AiError('AI_UNAVAILABLE', 503);
}
// Only the separately selected research catalogue can enter V3. Never
// identify an upload by name, hash, colour, confidence or a client flag.
// Chỉ nhận mã danh mục và đối chiếu hàm băm trước khi thử trên mẫu.
export async function catalogue(id: string) {
  guard();
  if (!/^[1-4]$/.test(id)) throw new AiError('UNKNOWN_SAMPLE', 404);
  const [name, hash] = reference[Number(id) - 1];
  const data = await readFile('/research/' + name + '.jpg').catch(() => {
    throw new AiError('AI_UNAVAILABLE', 503);
  });
  if (sha(data) !== hash) throw new AiError('AI_UNAVAILABLE', 503);
  return data;
}
// Kiểm độ sáng và độ rõ cơ bản, không suy ra ảnh là da hay có tổn thương.
export async function quality(image: Buffer) {
  const {
    data,
    info: { width: w, height: h },
  } = await sharp(image)
    .resize(512, 512, { fit: 'inside', withoutEnlargement: true })
    .greyscale()
    .raw()
    .toBuffer({ resolveWithObject: true });
  if (Math.min(w, h) < 128) return 'Ảnh quá nhỏ.';
  let sum = 0,
    edges = 0;
  for (let i = 0; i < data.length; i++) {
    sum += data[i];
    if (i > w && i < data.length - w && i % w > 0 && i % w < w - 1) {
      const d =
        4 * data[i] - data[i - 1] - data[i + 1] - data[i - w] - data[i + w];
      edges += d * d;
    }
  }
  if (sum / data.length < 18) return 'Ảnh quá tối.';
  if (sum / data.length > 240) return 'Ảnh quá sáng.';
  return edges / data.length < 9 ? 'Ảnh mờ hoặc thiếu chi tiết.' : '';
}
function ready() {
  return new Promise<boolean>((resolve) => {
    const socket = connect(workerPort, '127.0.0.1', () =>
      socket.write('ready\n'),
    );
    socket.setTimeout(1200, () => socket.destroy());
    socket.once('data', (d) => {
      resolve(d.toString().trim() === 'READY');
      socket.destroy();
    });
    socket.once('error', () => resolve(false));
    socket.once('close', () => resolve(false));
  });
}
type Preview = Awaited<ReturnType<typeof previewSkin>>;
type Reply = {
  state: string;
  app_activation_allowed: false;
  revision: number;
  message: string;
  story: Story;
  result?: Preview;
};
type Session = {
  rev: number;
  until: number;
  story: Story;
  sample?: string;
  digest?: string;
  cache?: Preview;
  last?: { key: string; hash: string; task: Promise<Reply> };
  busy?: boolean;
  blocked?: string;
  visible?: string;
};
const sessions = new Map<string, Session>();
const lifetime = 20 * 60 * 1000;
function invalidate(s: Session) {
  expirePreview(s.cache?.ref);
  s.cache = undefined;
  s.visible = undefined;
  s.rev++;
}
function fail(code = 'STALE_TURN', status = 409): never {
  throw new AiError(code, status);
}
// Ràng buộc lựa chọn gửi với đúng phiên và lần sửa hội thoại.
export function checkChatShare(
  patient: number,
  session: string | undefined,
  dto: {
    skinPreviewRef?: string;
    skinChatId?: string;
    skinChatRevision?: number;
    symptomSummaryResultId?: number;
    symptomSummarySourceVersion?: string;
  },
) {
  const {
    skinChatId: chat,
    skinChatRevision: revision,
    skinPreviewRef: ref,
  } = dto;
  if (!ref || !usesChatConsent()) {
    if (chat !== undefined || revision !== undefined)
      fail('SKIN_RESULT_INVALID');
    return;
  }
  if (!session || !chat || !revision) fail('SKIN_RESULT_INVALID');
  const s = sessions.get(session + ':' + patient + ':' + chat);
  if (
    !s ||
    s.busy ||
    s.until <= Date.now() ||
    s.blocked ||
    s.rev !== revision ||
    s.visible !== ref ||
    !['1', '2'].includes(s.sample ?? '')
  )
    fail('SKIN_RESULT_INVALID');
  return {
    chat,
    revision,
    summaryId: dto.symptomSummaryResultId,
    sourceVersion: dto.symptomSummarySourceVersion,
  };
}
const isSkip = (raw: string) =>
  /^(?:bỏ qua|bo qua|bỏ qua mô tả|xem ngay|không mô tả|khong mo ta)[.!]?$/iu.test(
    raw.trim(),
  );
type Normalize = (raw?: Buffer) => Promise<{ data: Buffer }>;
// Tách ảnh tự tải lên khỏi mẫu nghiên cứu ngay khi xử lý lượt chat.
export function skinTurn(
  patient: number,
  auth: string,
  input: Record<string, unknown>,
  photo: Buffer | undefined,
  normalize: Normalize,
): Promise<Reply> {
  guard();
  const qa55 = usesChatConsent();
  const session = sessionKey(auth);
  if (!session || !patient) fail('NOT_AUTHORIZED', 403);
  const { action, chat, key, revision, text = '', sample = '' } = input;
  if (
    [chat, key, action, text, revision, sample].some(
      (v) => typeof v !== 'string',
    ) ||
    typeof chat !== 'string' ||
    typeof key !== 'string' ||
    typeof revision !== 'string' ||
    typeof text !== 'string' ||
    typeof sample !== 'string' ||
    typeof action !== 'string' ||
    !/^[a-zA-Z0-9_-]{20,64}$/.test(chat) ||
    !/^[a-zA-Z0-9_-]{20,64}$/.test(key) ||
    !/^\d{1,6}$/.test(revision) ||
    ![
      'PHOTO',
      'REFERENCE',
      'MESSAGE',
      'DESCRIBE',
      'SKIP',
      'CLEAR',
      'SAFETY',
      'EDIT',
      ...(qa55 ? ['REPLACE'] : []),
    ].includes(action) ||
    text.length > 1200 ||
    Object.keys(input).some(
      (k) =>
        !['action', 'chat', 'key', 'revision', 'text', 'sample'].includes(k),
    )
  )
    fail('TURN_INVALID', 400);
  const now = Date.now();
  for (const [k, r] of sessions)
    if (r.until < now) {
      invalidate(r);
      sessions.delete(k);
    }
  const id = session + ':' + patient + ':' + chat;
  const s: Session = sessions.get(id) ?? {
    rev: 0,
    until: now + lifetime,
    story: {},
  };
  const answer = (state: string, message: string, result?: Preview): Reply => ({
    state,
    message,
    app_activation_allowed: false,
    revision: s.rev,
    story: { ...s.story },
    result,
  });
  const warning = alertFor(text);
  if (warning) {
    invalidate(s);
    // Keep the patient's words in a non-shareable warning response.
    if (warning === 'URGENT' && qa55 && demoScope() !== 'medai55qa') {
      s.story = addMessage(
        action === 'REPLACE' ? {} : s.story,
        text.trim(),
      ).story;
    }
    s.blocked = warning;
    s.last = undefined;
    return Promise.resolve(answer(warning, alerts[warning]));
  }
  if (action === 'SAFETY')
    return Promise.resolve(
      answer(
        'PHOTO_REQUIRED',
        'Mình giữ lời nhắn ở ô soạn. Hãy thêm ảnh trước khi gửi nhé.',
      ),
    );
  if (action === 'CLEAR') {
    invalidate(s);
    sessions.delete(id);
    return Promise.resolve(answer('CLEARED', ''));
  }
  if (s.blocked) fail('START_NEW_CHAT');
  if (
    !!photo !== (action === 'PHOTO') ||
    !!sample !== (action === 'REFERENCE') ||
    (action === 'REFERENCE' && !/^[1-4]$/.test(sample))
  )
    fail('TURN_INVALID', 400);
  const hash = sha(
    JSON.stringify([action, text, sample, revision, photo && sha(photo)]),
  );
  if (s.last?.key === key) {
    if (s.last.hash !== hash) fail();
    return s.last.task;
  }
  if (Number(revision) !== s.rev || s.busy) fail();
  if (!s.rev) {
    if (action !== 'PHOTO' && action !== 'REFERENCE')
      fail('PHOTO_REQUIRED', 400);
    if (sessions.size >= 128) fail('AI_BUSY', 429);
    sessions.set(id, s);
  } else if (
    (!s.sample && !(qa55 && s.digest)) ||
    action === 'PHOTO' ||
    action === 'REFERENCE'
  )
    fail();
  const rev = s.rev;
  const current = () => {
    if (s.rev !== rev || sessions.get(id) !== s) fail();
  };
  s.busy = true;
  const processTurn = async () => {
    const refId = s.sample || sample;
    s.visible = undefined;
    const image =
      refId || photo
        ? (await normalize(refId ? await catalogue(refId) : photo)).data
        : undefined;
    const digest = image ? sha(image) : s.digest;
    current();
    if (s.digest && s.digest !== digest) fail();
    const issue = image ? await quality(image) : '';
    current();
    const finish = (state: string, message: string, result?: Preview) => {
      current();
      s.rev++;
      s.until = Date.now() + lifetime;
      s.visible = result?.ref;
      return answer(state, message, result);
    };
    if (issue)
      return finish('RETAKE', issue + ' Chụp lại đủ sáng và rõ nét nhé.');
    if (!refId && qa55) {
      // Personal images never reach the worker. Later turns keep only the digest.
      s.digest = digest;
      const limit = 'Ứng dụng chưa thể xác định bệnh từ ảnh này.';
      if (action === 'EDIT') return finish('EDIT', 'Đã bỏ xác nhận trước.');
      if (action === 'PHOTO' && !text.trim())
        return finish(
          'OFFER',
          'Mình đã nhận ảnh. Bạn muốn kể thêm vùng da nào làm bạn khó chịu và từ khi nào không? Bạn cũng có thể bỏ qua.',
        );
      if (action === 'SKIP' || isSkip(text)) {
        s.story = {};
        return finish(
          'UNVERIFIED_IMAGE',
          'Ảnh qua kiểm tra độ sáng và độ rõ cơ bản. ' +
            limit +
            ' Bạn có thể xem lại và chọn gửi ảnh cho bác sĩ khi đặt lịch.',
        );
      }
      const parsed = addMessage(
        action === 'REPLACE' ? {} : s.story,
        text.trim(),
      );
      s.story = parsed.story;
      if (s.story.conflict) return finish('CHECK_MATCH', s.story.conflict);
      if (parsed.reply) return finish('CLARIFY', parsed.reply);
      const next = question(s.story);
      if (next) return finish('ASK_ONE', next);
      return finish(
        'REVIEW_STORY',
        limit +
          ' Bạn xem lại lời kể bên dưới. Chỉ những mục bạn chọn khi đặt lịch mới được gửi bác sĩ.',
      );
    }
    if (!image) fail();
    if (!refId) {
      const { story } = addMessage({}, text);
      s.story = story;
      return finish(
        'UNVERIFIED_IMAGE',
        stopReason('unverified', !!text.trim()),
      );
    }
    // Invalidate the previous handle even if the worker has gone offline.
    if (s.cache && action === 'EDIT') {
      s.cache = refreshPreview(s.cache.ref, session, patient, image);
      return finish('EDIT', 'Đã bỏ xác nhận trước.');
    }
    if (!(await ready())) fail('AI_UNAVAILABLE', 503);
    current();
    const skip = action === 'SKIP' || (qa55 && isSkip(text));
    const parsed = addMessage(
      action === 'REPLACE' ? {} : s.story,
      skip && qa55 ? '' : text.trim(),
    );
    // SKIP still checks for safety and conflicting sources. An unfinished
    // draft is not a new history or a symptom share.
    const story: Story =
      skip && !parsed.story.conflict
        ? demoScope() !== 'medai55qa'
          ? {}
          : { ...s.story }
        : parsed.story;
    const location = reference[Number(refId) - 1][2];
    if (story.where && !story.where.includes(location)) {
      story.conflict =
        'Vị trí chưa khớp chú thích vùng ảnh mẫu. Bạn đính chính vùng đang mô tả hoặc đổi ảnh nhé.';
    }
    const ask = question(story);
    const offer = action === 'REFERENCE' && !text.trim();
    const needResult =
      !story.conflict &&
      !offer &&
      action !== 'EDIT' &&
      (skip || (!parsed.reply && !ask));
    let result: Preview | undefined;
    if (needResult) {
      result = s.cache
        ? refreshPreview(s.cache.ref, session, patient, image)
        : await previewSkin(patient, () => Promise.resolve(image), session);
      if (s.rev !== rev || sessions.get(id) !== s) {
        expirePreview(result.ref);
        fail();
      }
      s.cache = result;
    } else if (s.cache) {
      // Rotate the capability without exposing the new handle.
      s.cache = refreshPreview(s.cache.ref, session, patient, image);
    }
    s.sample = refId;
    s.digest = digest;
    s.story = story;
    if (offer)
      return finish(
        'OFFER',
        'Mình đã nhận ảnh mẫu. Bạn có muốn kể vùng da này có gì khiến bạn bận tâm không? Bạn có thể bỏ qua.',
      );
    if (story.conflict) return finish('CHECK_MATCH', story.conflict);
    if (action === 'EDIT') return finish('EDIT', 'Đã bỏ xác nhận trước.');
    if (!result)
      return finish(parsed.reply ? 'CLARIFY' : 'ASK_ONE', parsed.reply || ask);
    const limitation = skip
      ? 'Chỉ dựa trên ảnh. Chưa có mô tả nên nhận xét còn hạn chế.'
      : 'Lời kể của bạn được ghi riêng, không thay đổi điểm so sánh ảnh.';
    const finding =
      result.consistent && result.scores[0] !== result.scores[1]
        ? 'Với ảnh mẫu, V3 cho điểm cao hơn ở nhóm ' +
          (result.scores[0] > result.scores[1] ? 'nấm da thân' : 'vảy nến') +
          '.'
        : 'Mình chưa thể xác định tình trạng da từ ảnh này. Kết quả chưa ổn định khi đổi hướng ảnh.';
    return finish(
      skip ? 'LIMITED_IMAGE_ONLY' : 'EXPLAIN_SEPARATELY',
      limitation +
        '\n\n' +
        finding +
        ' Đây chỉ là thử nghiệm hai lớp, chưa xác định được bệnh. Hãy để bác sĩ khám trực tiếp và mang theo thông tin về diễn biến, sản phẩm đã dùng.',
      result,
    );
  };
  const task = processTurn()
    .catch((e: unknown) => {
      if (s.last?.key === key) s.last = undefined;
      throw e;
    })
    .finally(() => {
      s.busy = false;
    });
  s.last = { hash, key, task };
  return task;
}
