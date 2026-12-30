import { HttpException } from '@nestjs/common';
export const VISIT_MESSAGES = {
  INVALID_FOLLOWUP: 'Khoảng ngày tái khám không hợp lệ hoặc thiếu lời dặn.',
  FOLLOWUP_EXISTS: 'Lượt này đã có đề nghị. Hãy mở đề nghị hiện có để sửa.',
  FOLLOWUP_ACTIVE:
    'Đề nghị đã có lịch tái khám đang hoạt động. Hãy mở lịch đó.',
  FOLLOWUP_REQUEST_REUSED:
    'Lần gửi trước đã có kết quả với lựa chọn khác. Hãy tải lại đề nghị và mở lịch đã tạo.',
  FOLLOWUP_LINK_IMMUTABLE: 'Không thể đổi liên kết tái khám của lịch đã tạo.',
  FOLLOWUP_DOCTOR_INACTIVE:
    'Bác sĩ chưa hoạt động. Hãy chủ động chọn bác sĩ khác.',
  RETRYABLE_TRANSACTION:
    'Có thao tác đồng thời. Vui lòng tải lại trạng thái và kiểm tra trước khi thử lại.',
  STALE_APPOINTMENT:
    'Lịch hoặc bản nháp vừa thay đổi. Hãy tải lại chi tiết trước khi thao tác.',
  VISIT_NOT_READY:
    'Chưa đủ điều kiện hoặc đã quá thời gian thao tác. Hãy tải lại lịch.',
  INVALID_VISIT_STATE: 'Trạng thái lịch không cho phép thao tác này.',
  REJECTION_REASON_REQUIRED: 'Vui lòng ghi lý do từ chối (1–2000 ký tự).',
  CANCEL_REASON_REQUIRED: 'Vui lòng ghi lý do hủy lịch (1–2000 ký tự).',
  INCOMPLETE_ENCOUNTER:
    'Vui lòng nhập đủ ghi nhận thăm khám, kết luận và hướng xử trí/lời dặn.',
  ENCOUNTER_LOCKED:
    'Kết quả đã hoàn tất hoặc lượt khám đã bắt đầu; không thể sửa lịch/nội dung này.',
} as const;
export class VisitError extends HttpException {
  constructor(code: keyof typeof VISIT_MESSAGES, status = 409) {
    super({ statusCode: status, code, message: VISIT_MESSAGES[code] }, status);
  }
}
export function encounterContent(
  dto: { observations: string; conclusion: string; instructions: string },
  final: boolean,
) {
  const content = {
    observations: dto.observations.trim(),
    conclusion: dto.conclusion.trim(),
    instructions: dto.instructions.trim(),
  };
  if (final && Object.values(content).some((v) => !v.length))
    throw new VisitError('INCOMPLETE_ENCOUNTER', 400);
  return content;
}
