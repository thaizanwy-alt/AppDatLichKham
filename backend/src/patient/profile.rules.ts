import { HttpException } from '@nestjs/common';

export const PROFILE_LABELS = {
  name: 'Họ và tên',
  birthDate: 'Ngày sinh',
  gender: 'Giới tính',
  phone: 'Số điện thoại',
  address: 'Địa chỉ liên hệ',
  cccd: 'CCCD',
  hasBhyt: 'Tình trạng BHYT',
  bhyt: 'Mã thẻ BHYT',
  email: 'Email',
  avatar: 'Ảnh đại diện',
} as const;
export const PROFILE_POLICY = {
  version: 1,
  required: ['name', 'birthDate', 'gender', 'phone', 'address'],
  labels: PROFILE_LABELS,
  maxLengths: {
    name: 100,
    address: 255,
    phone: 30,
    cccd: 12,
    bhyt: 15,
    email: 255,
    avatar: 255,
  },
  namePattern: "^[\\p{L}\\p{M} .’'\\-]+$",
  phonePattern: '^\\+?[0-9]{8,15}$',
  cccdPattern: '^[0-9]{12}$',
  bhytPattern: '^(?:[0-9]{10}|[A-Z0-9]{15})$',
  genders: ['male', 'female', 'other'],
  earliestBirthDate: '1900-01-01',
};
type Field = keyof typeof PROFILE_LABELS;
export type ProfileIssue = { field: Field; label: string; message: string };
export class ProfileError extends HttpException {
  constructor(
    public readonly issues: ProfileIssue[],
    incomplete = false,
  ) {
    super(
      {
        statusCode: 400,
        code: incomplete ? 'PROFILE_INCOMPLETE' : 'PROFILE_INVALID',
        message: incomplete
          ? 'Vui lòng bổ sung hồ sơ trước khi đặt lịch.'
          : 'Hồ sơ có thông tin chưa hợp lệ.',
        fields: issues,
      },
      400,
    );
  }
}
export function clinicDay(now = new Date()) {
  return new Date(now.getTime() + 7 * 3600000).toISOString().slice(0, 10);
}
export function birthDay(value: unknown): string | null {
  if (value == null || value === '') return null;
  if (typeof value !== 'string' && !(value instanceof Date)) return null;
  const source =
    value instanceof Date
      ? `${value.getFullYear()}-${String(value.getMonth() + 1).padStart(2, '0')}-${String(value.getDate()).padStart(2, '0')}`
      : value;
  if (
    !/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?(?:Z|[+-]\d{2}:\d{2})?)?$/.test(
      source,
    )
  )
    return null;
  const day = source.slice(0, 10),
    d = new Date(day + 'T00:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === day
    ? day
    : null;
}
export function profileAge(value: unknown, now = new Date()): number | null {
  const day = birthDay(value);
  if (!day || day < '1900-01-01' || day > clinicDay(now)) return null;
  const today = clinicDay(now);
  return (
    Number(today.slice(0, 4)) -
    Number(day.slice(0, 4)) -
    (today.slice(5) < day.slice(5) ? 1 : 0)
  );
}
export function normalizedText(value: unknown) {
  return typeof value === 'string'
    ? value.normalize('NFC').trim().replace(/\s+/gu, ' ')
    : '';
}
export function genderValue(value: unknown): string | null {
  return (
    (
      {
        Nam: 'male',
        Nữ: 'female',
        Khác: 'other',
        'Gender.male': 'male',
        'Gender.female': 'female',
        male: 'male',
        female: 'female',
        other: 'other',
      } as Record<string, string>
    )[String(value)] ?? null
  );
}
type ProfileInput = {
  name?: unknown;
  address?: unknown;
  birthDate?: unknown;
  gender?: unknown;
  phone?: unknown;
  cccd?: string | null;
  hasBhyt?: unknown;
  bhyt?: string | null;
};
// Tách điều kiện đặt lịch khỏi đăng ký tối thiểu và chỉ kiểm thẻ khi khai có bảo hiểm.
export function profileIssues(
  p: ProfileInput,
  now = new Date(),
  required = true,
): ProfileIssue[] {
  const issues: ProfileIssue[] = [];
  const add = (field: Field, message: string) =>
    issues.push({ field, label: PROFILE_LABELS[field], message });
  const name = normalizedText(p.name),
    address = normalizedText(p.address),
    day = birthDay(p.birthDate);
  if (
    (required || name) &&
    (name.length < 2 ||
      [...name].length > 100 ||
      !new RegExp(PROFILE_POLICY.namePattern, 'u').test(name) ||
      !/\p{L}/u.test(name))
  )
    add(
      'name',
      'Nhập họ tên từ 2 đến 100 ký tự chữ, có thể dùng dấu tiếng Việt.',
    );
  if (
    (required || (p.birthDate != null && p.birthDate !== '')) &&
    (!day || day < '1900-01-01' || day > clinicDay(now))
  )
    add(
      'birthDate',
      'Chọn ngày sinh hợp lệ, từ năm 1900 và không ở tương lai.',
    );
  if (
    (required || (p.gender != null && p.gender !== '')) &&
    !genderValue(p.gender)
  )
    add('gender', 'Chọn giới tính.');
  const phone = normalizedText(p.phone).replace(/[\s()-]/g, '');
  if (
    (required || phone) &&
    !new RegExp(PROFILE_POLICY.phonePattern).test(phone)
  )
    add(
      'phone',
      'Nhập số điện thoại từ 8 đến 15 chữ số, cho phép dấu + ở đầu.',
    );
  if (
    (required || address) &&
    ([...address].length < 5 ||
      [...address].length > 255 ||
      !/[\p{L}\p{N}]/u.test(address) ||
      [...address].some((c) => c.charCodeAt(0) < 32))
  )
    add('address', 'Nhập địa chỉ liên hệ từ 5 đến 255 ký tự.');
  if (p.cccd && !new RegExp(PROFILE_POLICY.cccdPattern).test(p.cccd))
    add('cccd', 'CCCD nếu khai phải gồm 12 chữ số.');
  if (p.hasBhyt != null && typeof p.hasBhyt !== 'boolean')
    add('hasBhyt', 'Chọn chưa khai báo, có hoặc không có BHYT.');
  if (
    p.hasBhyt === true &&
    !new RegExp(PROFILE_POLICY.bhytPattern).test(p.bhyt ?? '')
  )
    add('bhyt', 'Có BHYT cần mã thẻ 10 chữ số hoặc 15 ký tự chữ và số.');
  return issues;
}
export function bookingReadiness(p: ProfileInput, now = new Date()) {
  const fields = profileIssues(p, now);
  return { complete: fields.length === 0, fields };
}
export function assertBookingProfile(p: ProfileInput) {
  const fields = profileIssues(p);
  if (fields.length) throw new ProfileError(fields, true);
}
