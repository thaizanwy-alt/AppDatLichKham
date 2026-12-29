import { HttpException } from '@nestjs/common';
export const CLINIC = Object.freeze({
  timezone: 'Asia/Ho_Chi_Minh',
  days: 7,
  minDoctors: 2,
  maxDoctors: 3,
  slotMinutes: 15,
  weekdays: [1, 2, 3, 4, 5],
  periods: [
    { id: 'morning', label: 'Sáng', start: '08:00', end: '12:00' },
    { id: 'afternoon', label: 'Chiều', start: '13:00', end: '17:00' },
  ],
});
export class ShiftError extends HttpException {
  constructor(code: string, message: string, status = 409) {
    super({ statusCode: status, code, message }, status);
  }
}
export const vnToday = (now = new Date()) =>
  new Date(now.getTime() + 7 * 3600000).toISOString().slice(0, 10);
// Lấy bảy ngày lịch từ hôm nay theo giờ phòng khám, kể cả ngày nghỉ trong cửa sổ.
export function clinicDays(now = new Date()) {
  const day = vnToday(now);
  return Array.from({ length: CLINIC.days }, (_, i) =>
    new Date(Date.parse(day + 'T00:00:00Z') + i * 86400000)
      .toISOString()
      .slice(0, 10),
  );
}
export function openDay(day: string) {
  const d = new Date(day + 'T00:00:00Z');
  return (
    /^\d{4}-\d{2}-\d{2}$/.test(day) &&
    Number.isFinite(+d) &&
    d.toISOString().slice(0, 10) === day &&
    CLINIC.weekdays.includes(d.getUTCDay())
  );
}
export function registerDay(day: string, now = new Date()) {
  if (!clinicDays(now).includes(day))
    throw new ShiftError(
      'SHIFT_WINDOW',
      'Chỉ đăng ký trong 7 ngày lịch, gồm hôm nay theo giờ Việt Nam.',
      400,
    );
  if (!openDay(day))
    throw new ShiftError(
      'CLINIC_CLOSED',
      'Phòng khám đóng cửa thứ Bảy và Chủ nhật.',
      400,
    );
  return day;
}
// Khi đủ người vẫn cần phân biệt bác sĩ đã có ca để hiển thị quyền quản lý.
export function registrationOption(
  day: string,
  period: string,
  own: { type: string }[],
  count: number,
  now = new Date(),
) {
  const wanted =
    period === 'all'
      ? CLINIC.periods
      : CLINIC.periods.filter((p) => p.id === period);
  if (!clinicDays(now).includes(day))
    return { allowed: false, reason: 'Ngoài cửa sổ đăng ký 7 ngày.' };
  if (!openDay(day)) return { allowed: false, reason: 'Phòng khám đóng cửa.' };
  if (count >= CLINIC.maxDoctors && own.length === 0)
    return { allowed: false, reason: 'Ngày này đã đủ 3 bác sĩ.' };
  if (!wanted.length)
    return { allowed: false, reason: 'Buổi làm không hợp lệ.' };
  const started = wanted.some(
    (p) =>
      !own.some((a) => a.type === p.id) &&
      +new Date(`${day}T${p.start}:00+07:00`) <= +now,
  );
  return {
    allowed: !started,
    reason: started ? 'Buổi đã bắt đầu, chọn buổi hoặc ngày khác.' : null,
  };
}
// Loại ngày đóng cửa và giờ nghỉ giữa hai buổi trước khi kiểm ca cụ thể.
export function clinicBooking(wall: string, now = new Date()) {
  const day = wall.slice(0, 10);
  registerDay(day, now);
  const time = wall.slice(11, 16);
  if (!CLINIC.periods.some((p) => time >= p.start && time < p.end))
    throw new ShiftError(
      'CLINIC_HOURS',
      'Chọn giờ khám 08:00–11:45 hoặc 13:00–16:45.',
      400,
    );
}
// Tách các khung 15 phút trong từng buổi để tránh sinh giờ xuyên trưa.
export const clinicSlots = () =>
  CLINIC.periods.flatMap((p) => {
    const a = +p.start.slice(0, 2) * 60,
      b = +p.end.slice(0, 2) * 60;
    return Array.from(
      { length: (b - a) / 15 },
      (_, i) =>
        `${String(Math.floor((a + i * 15) / 60)).padStart(2, '0')}:${String((a + i * 15) % 60).padStart(2, '0')}`,
    );
  });
