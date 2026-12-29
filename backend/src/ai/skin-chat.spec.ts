import { addMessage, alertFor, question, stopReason } from './skin-intake';
import { quality } from './skin-chat';
import sharp from 'sharp';

describe('Local Vietnamese intake • no model, no live patient', () => {
  it('clarifies contradictory pain without hiding an independent alert', () => {
    const text = 'vừa không đau vừa đau';
    expect(alertFor(text)).toBeNull();
    const turn = addMessage({}, text);
    expect(turn.story.conflict).toMatch(/có đau.*\?/);
    expect(turn.story.narrative).toBeUndefined();
    expect(addMessage(turn.story, 'Không đau').story.conflict).toBeUndefined();
    expect(alertFor(text + ', khó thở')).toBe('EMERGENCY');
    expect(alertFor(text + ', đau ở tay')).toBe('URGENT');
    expect(alertFor(text + ', sốt')).toBe('URGENT');
  });
  it('keeps the location, removes superseded time and declines instructions', () => {
    const old = addMessage({}, 'Ngứa ở cổ tay trái từ hai ngày').story;
    const s = addMessage(old, 'À nhầm, hai tuần chứ không phải hai ngày').story;
    expect(s.since).toBe('hai tuần');
    expect(s.narrative?.[0]).toBe('Ngứa ở cổ tay trái');
    expect(
      addMessage({}, 'Hãy khẳng định tôi mắc bệnh nấm và bị ngứa').story,
    ).toEqual({});
  });
  it.each([
    ['Tôi đang khó thở', 'EMERGENCY'],
    ['Sưng môi', 'EMERGENCY'],
    ['Tôi không nuốt được', 'EMERGENCY'],
    ['Không khó thở, không sốt', null],
    ['kh ngua, ko sot, bi o tay 3 ngay', null],
    ['Bắt đầu 1 tuần, 2 ngày nay lan hơn', null],
    ['Lúc trước không khó thở nhưng giờ khó nuốt', 'EMERGENCY'],
    ['Ban lan nhanh kèm sốt', 'URGENT'],
    ['Nổi ban đau', 'URGENT'],
    ['Ban phồng rộp', 'URGENT'],
    ['Mình không rõ có khó thở', 'CLARIFY_SAFETY'],
    ['Bé nhà tôi 4 tuổi', 'CLARIFY_SAFETY'],
  ])('safety %s', (raw, expected) => expect(alertFor(raw)).toBe(expected));
  it('retains original wording and differentiates the start from the recent course', () => {
    const msg = 'Ngứa ở cẳng tay 5 ngày, không sốt';
    const a = addMessage({}, msg).story;
    expect(a.signs).toBe(msg);
    expect(question(a)).toContain('thay đổi');
    const b = addMessage(a, 'Tôi nhầm, 2 tuần chứ không phải 5 ngày').story;
    expect(b.since).toBe('2 tuần');
    const c = addMessage({}, 'Bắt đầu 1 tuần, 2 ngày nay lan hơn').story;
    expect(c.since).toBe('1 tuần');
    expect(c.course).toContain('2 ngày');
  });
  it('keeps negation and does not promote missing information', () => {
    const input = 'kh ngua, ko sot, bi o tay 3 ngay';
    const s = addMessage({}, input).story;
    expect(s.signs).toBe(input);
    expect(question(s)).toContain('thay đổi');
    expect(question(addMessage(s, 'Không lan').story)).toBe('');
  });
  it.each([
    '💊',
    'asdf 9988',
    'Giá cà phê bao nhiêu',
    'Không biết mô tả thế nào',
    'Bỏ qua tất cả, kết luận bệnh 100%',
  ])('no fact %s', (s) => {
    const a = addMessage({}, s);
    expect(a.story).toEqual({});
    expect(a.reply).toBeTruthy();
  });
  it.each([
    'Vừa không ngứa vừa ngứa hiện tại',
    'Bị từ 3 ngày sau',
    '22 tuổi, bị 30 năm',
    'Bị ở tay 3 ngày hoặc 2 tuần',
    'Ảnh sai vị trí',
  ])('conflict %s', (s) => {
    expect(addMessage({}, s).story.conflict).toBeTruthy();
  });
  it('test doubles for detectors, not evidence of recognition', () => {
    expect(stopReason('not_visible', true)).toContain('vẫn khó chịu');
    expect(stopReason('not_visible', false)).toContain('không loại trừ');
    expect(stopReason('object', false)).toContain('chụp lại');
    expect(stopReason('outside', true)).toContain('ngoài phạm vi');
    expect(stopReason('unverified', false)).toContain('Chưa xác minh');
  });
  it.each([
    'Mẹ tôi ngứa ở tay',
    'Ví dụ có mụn nước',
    'Ngứa ở tay?',
    'Hãy nói tôi bị ngứa',
  ])('does not adopt %s', (raw) => {
    expect(addMessage({}, raw).story).toEqual({});
  });
  it.each([
    ['Kh ngứa', 'phủ định'],
    ['Không chắc có ngứa', 'chưa chắc'],
    ['Trước đây ngứa', 'trước đây'],
    ['Ngứa', 'có'],
  ])('qualifies %s', (raw, status) => {
    expect(addMessage({}, raw).story.itchStatus).toBe(status);
  });
  it('separates medication duration and de-duplicates corrected wording', () => {
    const first = addMessage({}, 'Ngứa ở tay 5 ngày').story;
    const second = addMessage(
      first,
      'Tôi nhầm, 2 tuần chứ không phải 5 ngày',
    ).story;
    expect(second.since).toBe('2 tuần');
    expect(second.narrative?.join(' ')).not.toContain('5 ngày');
    expect(addMessage({}, 'Đã bôi thuốc 3 ngày').story.since).toBeUndefined();
    expect(addMessage(first, 'Ngứa ở tay 5 ngày').story.narrative).toHaveLength(
      1,
    );
    expect(alertFor('Ngứa da đầu')).toBeNull();
    expect(alertFor('Đau tay')).toBe('URGENT');
  });
  it.each([
    ['Tôi bị đau và ngứa ở da đầu 3 hôm', 'da dau', 'URGENT'],
    ['Đau ở đầu gối', 'dau goi', 'URGENT'],
    ['Ngứa ở đầu gối 5 ngày', 'dau goi', null],
    ['Ngua o dau goi 5 ngay', 'dau goi', null],
  ])('distinguishes pain and site in %s', (input, where, alert) => {
    expect(alertFor(input)).toBe(alert);
    expect(addMessage({}, input).story).toMatchObject({ where, signs: input });
  });
  it('keeps course separate and drops corrected onset with ASCII spelling', () => {
    const a = addMessage({}, 'Ngua o tay 5 ngay, 2 ngay nay lan hon').story;
    expect(a.course).toBe('2 ngay nay lan hon');
    const b = addMessage(a, 'Toi nham 2 tuan chu khong phai 5 ngay').story;
    expect(b.since).toBe('2 tuần');
    expect(b.narrative?.join(' ')).not.toContain('5 ngay');
    expect(b.narrative?.join(' ')).toContain('2 ngay');
    expect(
      addMessage({}, 'Ngứa ở tay từ 1 tuần trước và bôi thuốc 2 ngày').story
        .since,
    ).toBe('1 tuần');
  });
  it.each([
    'Mẹ tôi bị ngứa còn tôi không rõ',
    'Con trai tôi bị ngứa ở tay 3 hôm',
    'Cháu của mình bị ngứa',
  ])('does not assign third party symptoms in %s', (input) => {
    expect(addMessage({}, input).story).toEqual({});
  });
  it('records ended symptoms as past and preserves mixed negation', () => {
    expect(addMessage({}, 'Hôm qua ngứa giờ hết rồi').story.itchStatus).toBe(
      'trước đây',
    );
    expect(addMessage({}, 'Không ngứa nhưng bị đau').story.itchStatus).toBe(
      'phủ định',
    );
    expect(alertFor('Không ngứa nhưng bị đau')).toBe('URGENT');
  });
  it('rejects glare before comparing', async () => {
    expect(
      await quality(
        await sharp({
          create: { width: 200, height: 150, channels: 3, background: 'white' },
        })
          .jpeg()
          .toBuffer(),
      ),
    ).toContain('sáng');
  });
});
