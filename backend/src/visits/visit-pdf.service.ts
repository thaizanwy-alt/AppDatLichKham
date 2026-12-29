import { Injectable } from '@nestjs/common';
import { join } from 'node:path';
import { existsSync } from 'node:fs';
import { AiService } from '../ai/ai.service';
import type { Principal } from '../auth/access';
import { SLOT_MINUTES } from '../booking/booking.rules';
import { VisitService } from './visit.service';

import PDFDocument from 'pdfkit';
type Result = Awaited<ReturnType<VisitService['readPdf']>>;
type Field = readonly [label: string, value: unknown];

const missing = 'Chưa cung cấp';
const teal = '#00645F';
const ink = '#152D37';
const muted = '#435F6D';
const border = '#D3E3E2';
const mint = '#EBF6F3';
const margin = 42;
const bottom = 779;
const fonts = {
  normal:
    process.env.PDF_FONT_REGULAR ||
    join(
      process.cwd(),
      'fonts',
      existsSync(join(process.cwd(), 'fonts', 'arial.ttf'))
        ? 'arial.ttf'
        : 'Roboto-regular.ttf',
    ),
  bold:
    process.env.PDF_FONT_BOLD ||
    join(
      process.cwd(),
      'fonts',
      existsSync(join(process.cwd(), 'fonts', 'arialbd.ttf'))
        ? 'arialbd.ttf'
        : 'Roboto-bold.ttf',
    ),
};

function display(value: unknown): string {
  if (typeof value === 'number') return String(value);
  return typeof value === 'string' && value.trim() ? value.trim() : missing;
}

function dateOnly(value: unknown): string {
  if (typeof value !== 'string') return missing;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  return match ? [match[3], match[2], match[1]].join('/') : missing;
}

// Tính tuổi tại ngày khám theo giờ Việt Nam để in lại không đổi theo năm hiện tại.
export function visitAge(birth?: string | null, when?: Date | string) {
  if (!birth || !when) return null;
  const day = new Date(when);
  if (!Number.isFinite(day.getTime())) return null;
  const date = new Date(day.getTime() + 7 * 3600000).toISOString().slice(0, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(birth) || date < birth) return null;
  return (
    Number(date.slice(0, 4)) -
    Number(birth.slice(0, 4)) -
    Number(date.slice(5) < birth.slice(5))
  );
}
function clinicDate(value: unknown, duration?: number): string {
  if (typeof value !== 'string' && !(value instanceof Date)) return missing;
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return missing;
  const options = { timeZone: 'Asia/Ho_Chi_Minh' };
  const time = (d: Date) =>
    new Intl.DateTimeFormat('vi-VN', {
      ...options,
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
    }).format(d);
  const day = new Intl.DateTimeFormat('en-GB', {
    ...options,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(date);
  const end = duration
    ? '–' + time(new Date(date.getTime() + duration * 60000))
    : '';
  return `${time(date)}${end} · ${day}`;
}

function gender(value: unknown): string {
  switch ((typeof value === 'string' ? value : '').trim().toLowerCase()) {
    case 'male':
    case 'gender.male':
    case 'nam':
      return 'Nam';
    case 'female':
    case 'gender.female':
    case 'nữ':
      return 'Nữ';
    case 'other':
    case 'gender.other':
    case 'khác':
      return 'Khác';
    default:
      return missing;
  }
}

function layout(doc: PDFKit.PDFDocument, visit: Result, photo?: Buffer) {
  const a = visit.appointment;
  const e = visit.encounter;
  const s = e.snapshot ?? {};
  const patient = s.patient;
  const profile: Partial<NonNullable<Result['profile']>> = visit.profile ?? {};
  const clinic = s.clinic;
  const id = `#${a.id}`;
  const patientCode = a.patientId != null ? `PN-${a.patientId}` : missing;
  const width = doc.page.width - 2 * margin;
  let y = 0;

  function style(size: number, bold = false, color = ink) {
    doc
      .font(bold ? fonts.bold : fonts.normal)
      .fontSize(size)
      .fillColor(color);
  }

  function height(text: string, size: number, w: number, bold = false) {
    style(size, bold);
    return doc.heightOfString(text, { width: w, lineGap: 2 });
  }

  function at(
    text: string,
    x: number,
    top: number,
    w: number,
    size: number,
    bold = false,
    color = ink,
  ) {
    style(size, bold, color);
    doc.text(text, x, top, { width: w, lineGap: 2 });
  }

  function rule(x: number, top: number, w: number) {
    doc
      .save()
      .strokeColor(border)
      .lineWidth(0.7)
      .moveTo(x, top)
      .lineTo(x + w, top)
      .stroke()
      .restore();
  }

  function frame(top: number, h: number, fill = '#FFFFFF') {
    doc
      .save()
      .roundedRect(margin, top, width, h, 10)
      .fillAndStroke(fill, border)
      .restore();
  }

  function header(title: string, subtitle: string) {
    doc.save().rect(0, 0, doc.page.width, 7).fill(teal).restore();
    doc
      .save()
      .roundedRect(margin, 34, 30, 30, 7)
      .fill(teal)
      .rect(margin + 8, 47, 14, 4)
      .fill('#FFFFFF')
      .rect(margin + 13, 42, 4, 14)
      .fill('#FFFFFF')
      .restore();
    at('SMART HEALTHCARE', margin + 39, 37, width - 39, 11, true, teal);
    at('Hồ sơ khám bệnh', margin + 39, 53, width - 39, 9, false, muted);
    at(title, margin, 85, width, 25, true);
    at(subtitle, margin, 121, width, 10, false, muted);
    y = 145;
  }

  function next() {
    doc.addPage();
    header('PHIẾU KHÁM BỆNH', `Mã lượt khám ${id} · Tiếp theo`);
  }

  function space(needed: number) {
    if (y + needed > bottom) next();
  }

  function section(index: string, title: string) {
    space(58);
    at(index, margin, y + 4, 24, 10, true, teal);
    at(title, margin + 29, y, width - 29, 15, true);
    y += 28;
  }

  // Place bounded lines individually so the footer stays clear even for a
  // long unbroken value or several paragraphs in a clinical field.
  function paragraph(text: string, color = ink, x = margin, w = width) {
    const lineHeight = 15;
    for (const raw of text.split(/\r\n?|\n/)) {
      if (!raw) {
        space(lineHeight);
        y += lineHeight;
        continue;
      }
      const words = raw.split(/\s+/);
      let line = '';
      const flush = () => {
        space(lineHeight);
        at(line, x, y, w, 10.5, false, color);
        y += lineHeight;
        line = '';
      };
      style(10.5);
      for (const word of words) {
        const candidate = line ? line + ' ' + word : word;
        if (doc.widthOfString(candidate) <= w) {
          line = candidate;
        } else {
          if (line) flush();
          if (doc.widthOfString(word) <= w) line = word;
          else
            for (const char of word) {
              if (line && doc.widthOfString(line + char) > w) flush();
              line += char;
            }
        }
      }
      if (line) flush();
    }
  }

  function fields(rows: Field[][], fill = '#FFFFFF', reserve = 0) {
    const inner = width - 28;
    const heights = rows.map((row) => {
      const col = inner / row.length;
      return (
        Math.max(
          ...row.map(
            ([label, value]) =>
              height(label, 9, col - 10, true) +
              height(display(value), 10.5, col - 10),
          ),
        ) + 8
      );
    });
    const total = heights.reduce((sum, h) => sum + h, 0) + 12;
    if (total + reserve <= bottom - 145) {
      space(total + reserve);
      frame(y, total, fill);
      let rowTop = y + 8;
      rows.forEach((row, index) => {
        const col = inner / row.length;
        row.forEach(([label, value], column) => {
          const x = margin + 14 + column * col;
          at(label, x, rowTop, col - 10, 9, true, muted);
          at(
            display(value),
            x,
            rowTop + height(label, 9, col - 10, true) + 1,
            col - 10,
            10.5,
          );
        });
        if (index < rows.length - 1)
          rule(margin + 14, rowTop + heights[index] - 3, inner);
        rowTop += heights[index];
      });
      y += total + 10;
    } else {
      // Keep the final short fields and signature together after a long observation.
      const remaining = rows
        .flat()
        .map(
          ([label, value]) =>
            25 +
            Math.max(15, height(display(value), 10.5, width - 20)) +
            Math.max(0, height(label, 10, width - 20, true) - 16),
        );
      let tail = remaining.reduce((a, b) => a + b, reserve);
      for (const row of rows)
        for (const [label, value] of row) {
          space(reserve && tail <= bottom - 145 ? tail : 36);
          tail -= remaining.shift()!;
          at(label, margin + 10, y, width - 20, 10, true, muted);
          y += 16;
          paragraph(display(value), ink, margin + 10, width - 20);
          y += 9;
        }
    }
  }

  header('PHIẾU KHÁM BỆNH', `Mã lượt khám ${id} · Trạng thái Đã khám`);
  section('01', 'Thông tin bệnh nhân');
  fields([
    [
      ['Họ và tên', patient?.name],
      ['Mã bệnh nhân', patientCode],
    ],
    [
      ['Ngày sinh', dateOnly(patient?.birthDate)],
      [
        'Giới tính',
        gender(patient?.gender) +
          ' · Tuổi khi khám: ' +
          (visitAge(patient?.birthDate, s.apTime) ?? missing),
      ],
    ],
    [
      ['Số CCCD / giấy tờ định danh', profile.cccd],
      ['Điện thoại', profile.phone],
    ],
    [
      ['Email', profile.email],
      ['Mã BHYT', profile.hasBhyt === false ? 'Không có BHYT' : profile.bhyt],
    ],
    [['Địa chỉ liên hệ', profile.address]],
    [
      ['Người liên hệ khẩn cấp', null],
      ['Điện thoại liên hệ', null],
    ],
  ]);
  section('02', 'Thông tin đặt lịch');
  fields([
    [
      ['Mã lịch hẹn', id + ' · PK-' + a.id + '-V' + e.version],
      ['Chuyên khoa', visit.specialty],
    ],
    [
      ['Bác sĩ phụ trách', s.doctorName ?? a.doctorName],
      ['Hình thức', null],
    ],
    [
      [
        'Ngày giờ khám (giờ Việt Nam)',
        clinicDate(
          s.apTime ?? a.apTime,
          a.bookingManaged ? SLOT_MINUTES : undefined,
        ),
      ],
      ['Phòng khám', clinic?.name],
    ],
    [['Địa điểm hẹn', a.address]],
    [['Lý do đặt lịch', s.note ?? a.note]],
  ]);
  fields(
    [
      [
        [
          'Thông tin do bệnh nhân khai',
          `Tiền sử: ${missing}. Dị ứng: ${missing}. Thuốc đang dùng: ${missing}.`,
        ],
      ],
    ],
    mint,
  );
  if (visit.usesCurrentProfile) {
    paragraph(
      'Thông tin liên hệ, giấy tờ và chuyên khoa bổ sung từ hồ sơ hiện tại.',
      muted,
    );
  }

  doc.addPage();
  header('NỘI DUNG KHÁM', `Mã lượt khám ${id} · ${patientCode}`);
  paragraph(
    (e.version > 1 ? 'Bản đính chính · Phiên bản V' : 'Phiên bản V') +
      e.version +
      ' · Phát hành ' +
      clinicDate(e.issued) +
      ' · Bác sĩ ' +
      display(s.doctorName),
    ink,
  );
  if (e.historical)
    paragraph('Phiếu cũ: thông tin chỉ theo bản lưu còn có.', muted);
  if (e.explanation) paragraph('Giải thích đính chính: ' + e.explanation, ink);
  if (s.checkedInAt)
    paragraph(
      'Tiếp nhận: ' +
        display(s.intakeDoctor) +
        ' · ' +
        clinicDate(s.checkedInAt) +
        ' · Bắt đầu: ' +
        clinicDate(s.startedAt),
      muted,
    );
  section('03', 'Thông tin hỗ trợ trước khám');
  const summary = visit.symptomSummary;
  const summaryRows: Field[][] = summary
    ? [
        [
          [
            visit.summaryMode === 'MOCK'
              ? 'Tóm tắt triệu chứng · Mô phỏng nội bộ · Chỉ đọc'
              : visit.summaryMode === 'GEMINI'
                ? 'Tóm tắt do AI tạo · Gemini · Chỉ đọc'
                : visit.summaryMode === 'GROQ'
                  ? 'Tóm tắt do AI tạo · Groq · Chỉ đọc'
                  : 'Bản tóm tắt đã gửi · Chỉ đọc',
            'Nội dung bệnh nhân xác nhận gửi cùng lịch hẹn.',
          ],
        ],
        [['Triệu chứng', summary.symptoms]],
        [
          ['Thời điểm bắt đầu', summary.onset],
          ['Diễn biến', summary.progression],
        ],
      ]
    : [[['Tóm tắt triệu chứng', missing]]];
  const intake = visit.symptomIntake;
  if (summary && intake) {
    summaryRows.push([
      ['Tạo lúc (giờ Việt Nam)', clinicDate(intake.generatedAt)],
      ['Mã mô hình', intake.model],
    ]);
    const original = intake.original;
    if (
      summary.symptoms !== original.symptoms ||
      summary.onset !== original.onset ||
      summary.progression !== original.progression
    ) {
      summaryRows.push(
        [['Lời khai ban đầu', original.symptoms]],
        [
          ['Bắt đầu (gốc)', original.onset],
          ['Diễn biến (gốc)', original.progression],
        ],
      );
    } else {
      summaryRows[0][0] = [
        summaryRows[0][0][0],
        'Bệnh nhân xác nhận gửi nguyên văn lời khai ban đầu.',
      ];
    }
  }
  fields(summaryRows, mint);
  space(photo ? 142 : 75);
  at('Ảnh bệnh nhân gửi kèm', margin, y, width, 11, true);
  y += 21;
  if (photo) {
    frame(y, 109);
    doc.image(photo, margin + 14, y + 10, {
      fit: [154, 89],
      align: 'center',
      valign: 'center',
    });
    at(
      'Ảnh riêng tư đính kèm lượt khám',
      margin + 181,
      y + 18,
      width - 195,
      10.5,
      true,
    );
    at(
      visit.skinResult
        ? 'Bệnh nhân gửi kèm so sánh AI v3 trong ứng dụng. Chỉ phục vụ nghiên cứu, không phải chẩn đoán.'
        : 'Không kèm kết quả AI ảnh',
      margin + 181,
      y + 39,
      width - 195,
      10,
      false,
      muted,
    );
    y += 123;
  } else {
    fields([
      [
        [
          'Ảnh và hỗ trợ AI',
          a.patientImageId ? 'Ảnh đính kèm không khả dụng.' : missing,
        ],
      ],
    ]);
  }

  const signer = display(s.doctorName ?? a.doctorName);
  const signed = 'Thời điểm ghi kết luận: ' + clinicDate(e.finalizedAt);
  const signature =
    20 + height(signer, 10.5, width) + height(signed, 10.5, width);
  space(100 + signature);
  section('04', 'Kết luận khám của bác sĩ');
  fields(
    [
      [['Quan sát khi khám', e.observations]],
      [['Chẩn đoán / kết luận của bác sĩ', e.conclusion]],
      [['Hướng xử trí / lời dặn', e.instructions]],
      [
        [
          'Tái khám',
          visit.followup
            ? `${dateOnly(visit.followup.fromDate)} – ${dateOnly(visit.followup.toDate)}\n${display(visit.followup.advice)}`
            : missing,
        ],
      ],
    ],
    undefined,
    signature + 10,
  );
  space(signature);
  at('Bác sĩ phụ trách', margin, y, width, 9, true, muted);
  y += 14;
  paragraph(signer, ink, margin, width);
  y += 4;
  paragraph(signed, muted);

  const pages = doc.bufferedPageRange();
  for (let index = 0; index < pages.count; index++) {
    doc.switchToPage(pages.start + index);
    // Footers occupy the reserved bottom margin.
    const original = doc.page.margins.bottom;
    doc.page.margins.bottom = 0;
    rule(margin, 798, width);
    at(`${id} · ${patientCode}`, margin, 805, width - 90, 8.5, false, muted);
    style(8.5, false, muted);
    doc.text(`Trang ${index + 1} / ${pages.count}`, margin + width - 88, 805, {
      width: 88,
      align: 'right',
    });
    doc.page.margins.bottom = original;
  }
}

@Injectable()
export class VisitPdfService {
  constructor(
    private readonly visits: VisitService,
    private readonly images: AiService,
  ) {}

  // Dựng phiếu từ dữ liệu đã chốt, tách nội dung bệnh nhân gửi khỏi phần bác sĩ ghi.
  async bytes(id: number, user: Principal, version?: number): Promise<Buffer> {
    const visit = await this.visits.readPdf(id, user, version);
    const photo = visit.encounter.photo ?? undefined;
    return this.visits.document(
      id,
      visit.encounter.version,
      () =>
        new Promise<Buffer>((resolve, reject) => {
          const date = new Date(visit.encounter.finalizedAt);
          const doc = new PDFDocument({
            size: 'A4',
            margins: { top: 42, left: margin, right: margin, bottom: 56 },
            bufferPages: true,
            info: {
              Title: 'Phiếu khám bệnh',
              CreationDate: date,
              ModDate: date,
            },
          });
          const chunks: Buffer[] = [];
          doc.on('data', (chunk: Buffer) => chunks.push(chunk));
          doc.on('end', () => resolve(Buffer.concat(chunks)));
          doc.on('error', reject);
          layout(doc, visit, photo);
          doc.end();
        }),
    );
  }
}
