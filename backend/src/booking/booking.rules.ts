import { permissions } from '../visits/workflow';
import { HttpException } from '@nestjs/common';
import { CLINIC, clinicSlots } from '../doctor/clinic-policy';

export const OCCUPYING = [0, 1, 4] as const;
export const CANCELLED = -2;
export const SLOT_MINUTES = CLINIC.slotMinutes;
const MINUTE = 60000;
export const BOOKING_MESSAGES = {
  INVALID_APPOINTMENT_TIME:
    'Ngày giờ không hợp lệ. Hãy chọn giờ Việt Nam trong khung 08:00–11:45 hoặc 13:00–16:45, mỗi 15 phút.',
  PAST_APPOINTMENT: 'Giờ khám phải ở trong tương lai.',
  OUTSIDE_SCHEDULE: 'Bác sĩ không có ca làm phù hợp cho toàn bộ lượt khám này.',
  APPOINTMENT_CONFLICT:
    'Bác sĩ hoặc bạn đã có lịch trùng khung khám. Vui lòng chọn lại.',
  APPOINTMENT_NOT_EDITABLE:
    'Không thể tự đổi hoặc hủy lịch này. Vui lòng liên hệ phòng khám.',
  DOCTOR_NOT_FOUND: 'Không tìm thấy bác sĩ phù hợp.',
  BOOKING_IMAGE_IMMUTABLE:
    'Ảnh đã gửi cùng lịch không thể thay đổi khi đổi lịch.',
} as const;
export class BookingError extends HttpException {
  constructor(
    public readonly code: keyof typeof BOOKING_MESSAGES,
    status = 409,
  ) {
    super(
      { statusCode: status, code, message: BOOKING_MESSAGES[code] },
      status,
    );
  }
}
// Kiểm giờ đặt theo quy ước của phòng khám trước khi đối chiếu ca.
export function bookingTime(value: string, now = new Date()) {
  const m =
    /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,3}))?(Z|[+-]\d{2}:\d{2})$/.exec(
      value,
    );
  if (!m) throw new BookingError('INVALID_APPOINTMENT_TIME', 400);
  const [year, month, day, hour, minute, second] = m.slice(1, 7).map(Number);
  const calendar = new Date(
    Date.UTC(year, month - 1, day, hour, minute, second),
  );
  if (
    year < 2000 ||
    year > 2100 ||
    calendar.getUTCFullYear() !== year ||
    calendar.getUTCMonth() !== month - 1 ||
    calendar.getUTCDate() !== day ||
    hour > 23 ||
    minute > 59 ||
    second !== 0 ||
    Number(m[7] ?? 0) !== 0 ||
    (m[8] !== 'Z' &&
      (Number(m[8].slice(1, 3)) > 14 ||
        Number(m[8].slice(4)) > 59 ||
        (Number(m[8].slice(1, 3)) === 14 && Number(m[8].slice(4)) !== 0)))
  ) {
    throw new BookingError('INVALID_APPOINTMENT_TIME', 400);
  }
  const instant = new Date(value);
  if (!Number.isFinite(instant.getTime()))
    throw new BookingError('INVALID_APPOINTMENT_TIME', 400);
  const vn = new Date(instant.getTime() + 7 * 60 * MINUTE);
  const min = vn.getUTCMinutes();
  const slot = vn.toISOString().slice(11, 16);
  if (
    min % SLOT_MINUTES !== 0 ||
    !CLINIC.periods.some((p) => slot >= p.start && slot < p.end)
  ) {
    throw new BookingError('INVALID_APPOINTMENT_TIME', 400);
  }
  if (instant.getTime() <= now.getTime())
    throw new BookingError('PAST_APPOINTMENT', 400);
  return {
    instant,
    wall: vn.toISOString().slice(0, 19).replace('T', ' '),
    endWall: new Date(vn.getTime() + SLOT_MINUTES * MINUTE)
      .toISOString()
      .slice(0, 19)
      .replace('T', ' '),
  };
}
export function bookingSlots(): string[] {
  return clinicSlots();
}
export function bookingDay(value: string) {
  const instant = new Date(`${value}T00:00:00Z`);
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(value) ||
    !Number.isFinite(instant.getTime()) ||
    instant.toISOString().slice(0, 10) !== value ||
    +value.slice(0, 4) < 2000 ||
    +value.slice(0, 4) > 2100
  ) {
    throw new BookingError('INVALID_APPOINTMENT_TIME', 400);
  }
  return value;
}
export function editable(
  status: number | null,
  instant: Date,
  now = new Date(),
) {
  if (
    !permissions({ confirmCondition: status, apTime: instant }, now)
      .canReschedule
  )
    throw new BookingError('APPOINTMENT_NOT_EDITABLE');
}
