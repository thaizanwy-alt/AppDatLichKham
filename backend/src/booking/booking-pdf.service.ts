import { Injectable } from '@nestjs/common';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { BookingService } from './booking.service';
import PDFDocument from 'pdfkit';
type Ticket = {
  id: number;
  patientId: number | null;
  doctorName: string | null;
  apTime: Date | string;
  address?: string | null;
  confirmCondition: number | null;
  note?: string | null;
  parentAppointmentId?: number | null;
  followupRecommendationId?: number | null;
  followupContext?: Record<string, unknown> | null;
};
function printable(value: unknown) {
  return typeof value === 'string' ? value : '';
}
export const STATUS_LABEL: Record<number, string> = {
  0: 'Chờ duyệt',
  1: 'Đã xác nhận',
  2: 'Đã khám xong',
  3: 'Vắng mặt',
  4: 'Tái khám',
  '-1': 'Từ chối',
  '-2': 'Đã hủy',
};
// Chỉ đưa nội dung phiếu hẹn lên giấy, không thay thế kết luận đã phát hành.
export function bookingPdfLines(row: Ticket): string[] {
  const vn = new Date(new Date(row.apTime).getTime() + 7 * 3600000);
  return [
    `Mã lịch hẹn: ${row.id}`,
    `Mã bệnh nhân: ${row.patientId}`,
    `Bác sĩ: ${row.doctorName}`,
    `Giờ khám Việt Nam (UTC+07): ${vn.toISOString().slice(0, 16).replace('T', ' ')}`,
    `Địa điểm: ${row.address ?? 'Chưa cập nhật'}`,
    `Trạng thái: ${(row.confirmCondition === null ? undefined : STATUS_LABEL[row.confirmCondition]) ?? 'Chưa xác định'}`,
    `Ghi chú: ${row.note ?? ''}`,
    ...(row.parentAppointmentId
      ? [
          `Tái khám từ lượt: ${row.parentAppointmentId}`,
          `Mã đề nghị: ${row.followupRecommendationId}`,
          `Khoảng ngày đề nghị: ${printable(row.followupContext?.fromDate)} – ${printable(row.followupContext?.toDate)}`,
          `Lời dặn tái khám: ${printable(row.followupContext?.advice) ?? ''}`,
        ]
      : []),
  ];
}
@Injectable()
export class BookingPdfService {
  constructor(private readonly bookings: BookingService) {}
  async bytes(id: number): Promise<Buffer> {
    const row = await this.bookings.record(id);
    return this.fromRecord(row);
  }
  async fromRecord(row: Ticket): Promise<Buffer> {
    return new Promise((resolve, reject) => {
      const doc = new PDFDocument({ compress: false });
      const chunks: Buffer[] = [];
      doc.on('data', (chunk: Buffer) => chunks.push(chunk));
      doc.on('end', () => resolve(Buffer.concat(chunks)));
      doc.on('error', reject);
      const font = join(process.cwd(), 'fonts', 'Roboto-regular.ttf');
      if (existsSync(font)) doc.font(font);
      doc.fontSize(18).text('PHIẾU HẸN KHÁM', { align: 'center' });
      doc.moveDown();
      for (const line of bookingPdfLines(row)) {
        doc.fontSize(12).text(line);
        doc.moveDown(0.5);
      }
      doc.end();
    });
  }
}
