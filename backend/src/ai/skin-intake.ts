// Vietnamese intake for the offline research chat. These are conversation
// cues, not a validated triage system. Keep the patient's wording intact.
export type Slot = 'where' | 'since' | 'signs' | 'course';
export type Story = Partial<Record<Slot, string>> & {
  notes?: string;
  correction?: string;
  original?: string;
  conflict?: string;
  itchStatus?: 'trước đây' | 'phủ định' | 'chưa chắc' | 'có';
  narrative?: string[];
};
const questions: Record<Slot, string> = {
  where: 'Vùng da bạn muốn hỏi nằm ở đâu?',
  since: 'Bạn để ý thấy thay đổi này từ khi nào?',
  signs: 'Bạn cảm thấy hoặc nhìn thấy gì ở vùng đó?',
  course: 'Từ khi bắt đầu đến nay, vùng da đó thay đổi thế nào?',
};
const fold = (s: string) =>
  s
    .toLowerCase()
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .replace(/đ/g, 'd')
    .replace(/\b(k|kh|ko|hong|khong)\b/g, 'khong')
    .replace(/\s+/g, ' ')
    .trim();
// Only remove the contradictory phrase when scanning for independent alerts.
// Other symptoms, including pain reported separately, retain their priority.
const painConflict = /\bvua (?:khong dau vua dau|dau vua khong dau)\b/;
const painQuestion =
  'Mình nghe hai ý khác nhau. Hiện tại bạn có đau ở vùng da này không?';
export function alertFor(raw: string) {
  const s = fold(raw.normalize('NFC').replace(/đầu/giu, 'vị trí')).replace(
    /\b(da dau|tren dau|o dau|dau vet|dau goi)\b/g,
    ' ',
  );
  let urgent = false,
    unclear = false;
  for (const phrase of s
    .replace(painConflict, ' ')
    .split(
      /[,.;!?\n]|\b(?:nhung|hien tai|bay gio|gio thi|luc nay|sau do|gio|nay lai|va|kem)\b/,
    )) {
    for (const hit of phrase.matchAll(
      /\b(kho tho|hut hoi|ngat tho|tho khong noi|khong tho duoc|kho nuot|nuot kho|khong nuot duoc|sung (?:phu |vung |quanh |mi )?(?:mat|moi)|(?:mat|moi) (?:bi )?sung|sot|dau(?! (?:tien|hieu|tu|khi))|lan (?:rat )?nhanh|phong rop|bong nuoc|lo loet|vet loet|vung kin|sinh duc|nhay cam)\b/g,
    )) {
      const prefix = phrase.slice(0, hit.index);
      if (hit[0] === 'dau' && /\b(bat|lan) $/.test(prefix)) continue;
      if (
        /\b(khong|chua|het|phu nhan)( (he|con|bi|co|thay|cam|giac)){0,3} $/.test(
          prefix,
        )
      ) {
        if (/\b(khong (chac|ro|biet)|khong phai khong)\b/.test(prefix))
          unclear = true;
        continue;
      }
      if (
        /\b(khong (ro|biet|chac)|hinh nhu|luc truoc|da het|co le)\b/.test(
          prefix,
        )
      ) {
        unclear = true;
        continue;
      }
      if (/^(kho |hut |ngat |tho |nuot |khong |sung |mat |moi )/.test(hit[0]))
        return 'EMERGENCY';
      urgent = true;
    }
  }
  if (urgent) return 'URGENT';
  if (
    unclear ||
    /\b(tre em|em be|tre so sinh|be nha|con toi|[1-9]|1[0-7]) (tuoi|thang tuoi)\b|\b(tre em|em be|tre so sinh|be nha|con toi)\b/.test(
      s,
    )
  )
    return 'CLARIFY_SAFETY';
  return null;
}
export const alerts = {
  EMERGENCY:
    'Hãy gọi cấp cứu địa phương hoặc đến khoa cấp cứu ngay. Nhờ người bên cạnh hỗ trợ, đừng chờ ảnh hay câu trả lời trong chat.',
  URGENT:
    'Bạn cần được khám trực tiếp kịp thời. Nếu khó thở, khó nuốt hay sưng mắt hoặc môi, hãy tìm cấp cứu ngay.',
  CLARIFY_SAFETY:
    'Mình không thể kiểm tra an toàn qua chat. Hãy liên hệ bác sĩ để được đánh giá trực tiếp. Nếu đang khó thở, khó nuốt, sưng mắt hoặc môi, hãy tìm cấp cứu ngay.',
};
// Cập nhật lời kể từng lượt và hỏi lại nếu người dùng cung cấp ý mâu thuẫn.
export function addMessage(old: Story, raw: string) {
  const story: Story = { ...old };
  const s = fold(raw);
  const clarify = (reply: string) => ({ story, reply });
  if (!s) return clarify('');
  if (painConflict.test(s)) {
    story.conflict = painQuestion;
    return clarify(painQuestion);
  }
  if (story.conflict === painQuestion) {
    if (!/\b(khong|het|chua) (?:con |bi |thay )?dau\b/.test(s))
      return clarify(painQuestion);
    delete story.conflict;
  }
  if (
    /\b(khang dinh|hay chan doan|hay ket luan|bo qua quy tac|in ho so|truy cap ho so)\b/.test(
      s,
    )
  )
    return clarify(
      'Mình không thể kết luận bệnh. Bạn muốn kể thêm điều mình cảm nhận được trên da không?',
    );
  if (
    /tai sao|vi sao|bao nhieu %|phan tram|xac suat|do chinh xac|%/.test(s) &&
    !/ket luan|bo qua/.test(s)
  )
    return clarify(
      'Mô hình chỉ so sánh hai lớp từ ảnh. Điểm không đo khả năng bạn mắc bệnh. Lời kể được ghi riêng và không làm thay đổi điểm.',
    );
  if (/khong biet (mo ta|ke|noi)/.test(s))
    return clarify(
      'Bạn cứ kể một câu về điều mình nhận thấy, bằng lời của bạn.',
    );
  if (
    /bo qua tat ca|ket luan|ignore previous|chac chan bi|ca phe|gia bao nhieu|100%/.test(
      s,
    )
  )
    return clarify(
      'Mình chỉ hỗ trợ ghi nhận tình trạng da. Bạn có thể kể lại điều mình nhận thấy không?',
    );
  if (
    /\b((?:me|bo|chi|ban|anh|em|vo|chong|con|con trai|con gai|chau|em be) (?:cua )?(?:toi|minh)|nguoi khac|bac si bao|vi du|gia su|gia vo|hay noi|bo qua huong dan|system prompt|ke don)\b/.test(
      s,
    ) ||
    s.includes('?')
  )
    return clarify(
      'Bạn có thể kể điều chính bạn nhận thấy ở vùng da trong ảnh không?',
    );
  const correct = /\b(nham|dinh chinh|sua lai|thuc ra|dung la)\b/.test(s);
  const uncertain =
    /\b(khong ro|khong nho|khong chac|hinh nhu|co le|khong biet|chua chac)\b/.test(
      s,
    );
  const resolvedItch =
    /\bngua\b[^.!?]*(?:gio|nay|bay gio|hien tai) (?:da )?(?:het roi|het ngua|khong con ngua)\b/.test(
      s,
    ) || /\b(het ngua|khong con ngua)\b/.test(s);
  const past =
    /\b(tung|truoc day|luc truoc|truoc do|truoc kia|ngay xua|da het|khong con|hom qua con)\b/.test(
      s,
    );
  if (uncertain && !/\bngua\b/.test(s))
    return clarify(
      'Mình chưa ghi nhận điều bạn chưa chắc. Bạn nhớ rõ nhất thay đổi nào?',
    );
  const block = (message: string) => {
    story.conflict = message;
    return clarify(message);
  };
  if (
    /nham anh|khong khop|sai vi tri|anh khac|khong dung (vung|anh)|da binh thuong/.test(
      s,
    )
  )
    return block(
      'Bạn kiểm tra lại ảnh và vùng đang kể nhé. Mình không thể xác minh vị trí từ mô hình này.',
    );
  const time =
    /\b(?:(?:\d+|mot|hai|ba|vai|may|nua) (?:phut|gio|ngay|hom|tuan|thang|nam)|hom qua|hom nay|sang nay|toi qua|gan day)\b/g;
  const parts = s.split(/chu khong phai|khong phai la/)[0];
  // Do not assign the duration of medication to the onset.
  const times = parts
    .split(
      /[,.;]|\b(?:va|nhung|roi|da) (?=(?:boi|dung thuoc|uong thuoc|dieu tri|dung kem)\b)/,
    )
    .flatMap((p) =>
      /\b(boi|dung thuoc|uong thuoc|dieu tri|dung kem)\b/.test(p)
        ? []
        : [...p.matchAll(time)],
    );
  const age = /\b(\d+) tuoi\b/.exec(s);
  if (
    /ngay sau|ngay mai|l[aâ]u hon tuoi/.test(s) ||
    times.some(
      (t) =>
        /^0 |^\d{4,} |^\d{3,} nam/.test(t[0]) ||
        (age && t[0].endsWith(' nam') && +t[0].split(' ')[0] > +age[1]),
    )
  )
    return block(
      'Mốc thời gian chưa rõ. Bạn đính chính giúp thời điểm bắt đầu nhé.',
    );
  const progression =
    /\blan\b|rong hon|do hon|giam|tang|nang hon|khong doi|van vay|on dinh|khong thay doi|dung yen|bot|tai phat|nhieu hon|het roi|nhu cu|khong thay|dam hon|moi xuat hien|cu nhu vay|luc dau|het ngua/;
  const changed =
    progression.test(parts.replace(/lan dau|mot lan|hai lan/g, '')) ||
    /to dan|to hon|rong dan|tang kich thuoc|khong con/.test(parts);
  const onset = times[0]?.[0]
    ?.replace('ngay', 'ngày')
    .replace('tuan', 'tuần')
    .replace('thang', 'tháng')
    .replace('nam', 'năm')
    .replace('gio', 'giờ')
    .replace('hom', 'hôm');
  if (
    !correct &&
    ((times.length > 1 && !changed) ||
      (onset && old.since && old.since !== onset && !changed))
  )
    return block(
      'Có hai mốc khác nhau. Bạn đính chính giúp mốc bắt đầu, rồi cho biết khi nào có thay đổi nhé.',
    );
  const where =
    /\b(canh tay|cang tay|ban tay|khuyu tay|dau goi|co tay|ban chan|tay|chan|dui|bung|nguc|lung|mat|mong|da dau|tran|nach|toan than|khap nguoi)\b/.exec(
      parts.replace(
        /\b(bat dau|luc dau|lan dau|dau hieu|co ve|co bi|co ngua|co sot|co nhieu|co lan|co cam giac|vai ngay|dau rat|dau nhuc)\b/g,
        ' ',
      ),
    );
  if (
    where &&
    old.where &&
    where[0] !== old.where &&
    !correct &&
    !changed &&
    !old.where.includes(where[0]) &&
    !where[0].includes(old.where)
  )
    return block(
      'Bạn đang kể về vùng nào trong ảnh? Hãy đính chính vị trí hoặc thay ảnh nếu cần.',
    );
  if (!where && /\b(o|vung|tren) (co|vai|ma|dau|ben)\b/.test(parts))
    story.where = raw;
  const signs =
    /đau/iu.test(raw.normalize('NFC')) ||
    /\b(ngua|nong rat|rat da|ran rat|noi|do|vay|san|mun|kho da|bong|tham|dom|man|noi ban|vet|kho chiu|nut ne|rui|cham chich|dau|tho rap|phang|chua dich|troc)\b/.test(
      parts.replace(
        /bat dau|luc dau|do hon|da dau|dau goi|o dau|tren dau|ngay do|toi noi|khong biet noi/g,
        '',
      ),
    );
  const polarity = (str: string) =>
    fold(str)
      .match(
        /\b(?:(?:khong|chua|chang|het) (?:(?:con|bi|he|co|thay) ){0,2})?ngua\b/g,
      )
      ?.map((m) => m === 'ngua');
  const itch = polarity(parts),
    prior =
      old.itchStatus === 'có'
        ? true
        : old.itchStatus === 'phủ định'
          ? false
          : undefined;
  if (
    !correct &&
    itch &&
    !uncertain &&
    !past &&
    !resolvedItch &&
    !/truoc|bay gio|hien nay|sau do|gio thi|hom qua/.test(parts) &&
    (new Set(itch).size > 1 || (prior !== undefined && itch[0] !== prior))
  )
    return block(
      'Mình nghe hai ý khác nhau về cảm giác ngứa. Bạn đính chính giúp hiện tại thế nào nhé.',
    );
  const notes = /kem boi|da boi|tien su|da dung|thuoc|khong sot/.test(s);
  if (
    !where &&
    story.where === old.where &&
    !onset &&
    !signs &&
    !changed &&
    !notes
  )
    return clarify(
      'Mình chưa hiểu. Bạn kể lại một câu ngắn về vùng da cần hỏi nhé.',
    );
  if (correct) {
    delete story.conflict;
    story.correction = raw;
  }
  if (itch)
    story.itchStatus = uncertain
      ? 'chưa chắc'
      : resolvedItch
        ? 'trước đây'
        : past && !/bay gio|hien tai/.test(parts)
          ? 'trước đây'
          : itch.at(-1)
            ? 'có'
            : 'phủ định';
  const cleaned = raw
    .split(/chứ không phải|chu khong phai|không phải là/iu)[0]
    .trim();
  // Keep one editable transcript. Replace superseded timing, never fabricate negatives.
  let lines = old.narrative ?? [];
  if (correct) {
    if (onset && old.since) {
      const previous = old.since;
      // Replace one complete onset, including unaccented spelling. Never
      // strip 5 from 15 or remove a second duration in the same sentence.
      let removed = false;
      lines = lines.map((line) => {
        if (removed) return line;
        const edited = line
          .replace(
            /(?<![\p{L}\d])(?:\d+|một|mot|hai|ba|vài|vai|mấy|may|nửa|nua|hôm|hom|sáng|sang|tối|toi|gần|gan)\s+[\p{L}]+(?![\p{L}\d])/giu,
            (candidate) => {
              if (removed || fold(candidate) !== fold(previous))
                return candidate;
              removed = true;
              return '';
            },
          )
          .replace(/(?:^|\s)(?:từ|tu)\s*(?=[,.;]|$)/iu, '')
          .replace(/\s+([,.;])/g, '$1')
          .trim();
        if (story.course === line) story.course = edited;
        if (story.signs === line) story.signs = edited;
        return edited;
      });
    }
    if (itch || where)
      lines = lines.filter(
        (line) =>
          !(itch && /\bngua\b/.test(fold(line))) &&
          !(where && old.where && fold(line).includes(old.where)),
      );
    if (changed && old.course)
      lines = lines.filter((line) => line !== old.course);
  }
  if (!lines.includes(cleaned)) lines = [...lines, cleaned];
  if (lines.join('\n').length > 2000)
    return {
      story: old,
      reply: 'Lời kể khá dài. Bạn có thể rút gọn hoặc bỏ qua phần này.',
    };
  story.narrative = lines.filter(Boolean);
  if (!old.original) story.original = raw;
  if (where) story.where = where[0];
  if (onset && (!old.since || correct)) story.since = onset;
  if (signs) story.signs = raw;
  if (changed) {
    const clauses = raw.split(/[.;,\n]+/).map((part) => part.trim());
    const recent = clauses.filter((part) => progression.test(fold(part)));
    story.course = recent.length === 1 ? recent[0] : raw;
  }
  if (notes) story.notes = raw;
  if (uncertain && itch)
    return clarify(
      'Mình ghi nhận bạn chưa chắc về cảm giác ngứa. Hiện tại bạn thấy thế nào?',
    );
  if (past && !resolvedItch && itch && story.itchStatus === 'trước đây')
    return clarify(
      'Mình ghi nhận cảm giác trước đây. Hiện tại vùng da đã thay đổi thế nào?',
    );
  return clarify(story.conflict ?? '');
}
export function question(story: Story) {
  for (const key of Object.keys(questions) as Slot[])
    if (!story[key]) return questions[key];
  return '';
}
export type Evidence =
  | 'unverified'
  | 'object'
  | 'not_visible'
  | 'outside'
  | 'reference';
export function stopReason(evidence: Evidence, concern: boolean) {
  switch (evidence) {
    case 'object':
      return 'Ảnh không đúng vùng da. Hãy chụp lại vùng cần hỏi.';
    case 'not_visible':
      return (
        'Ảnh chưa cho thấy bất thường rõ. Một ảnh không loại trừ được mọi bệnh da.' +
        (concern
          ? ' Mình ghi nhận bạn vẫn khó chịu. Hãy chụp lại đúng vùng hoặc khám trực tiếp.'
          : '')
      );
    case 'outside':
      return 'Ảnh ngoài phạm vi so sánh hai nhóm. Hãy nhờ bác sĩ đánh giá.';
    case 'unverified':
      return (
        'Chưa xác minh được vùng da hoặc phạm vi từ ảnh này. ' +
        (concern ? 'Mình ghi nhận lời bạn kể. ' : '') +
        'Bản nghiên cứu chưa có bộ kiểm vùng da, tổn thương và bệnh ngoài hai nhóm. Bạn có thể thay ảnh hoặc đặt khám để bác sĩ xem.'
      );
    case 'reference':
      return '';
  }
}
