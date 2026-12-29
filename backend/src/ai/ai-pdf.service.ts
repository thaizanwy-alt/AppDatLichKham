import { Injectable } from '@nestjs/common';
import { join } from 'node:path';
import { Principal } from '../auth/access';
import { AiService } from './ai.service';
import { AiError } from './ai-inference';
import PDFDocument from 'pdfkit';
type PdfData = {
  id: number;
  completedAt: string | Date;
  source: string;
  modelVersion: string;
  kind: string;
  input: { text: string; imageId?: string };
  output: {
    summary: string;
    findings: string[];
    missingInformation: string[];
    limitations: string[];
    labels: { label: string; score: number; scoreKind: string }[];
  };
};
function usable(value: unknown): value is PdfData {
  if (!value || typeof value !== 'object') return false;
  const r: Record<string, unknown> = { ...value };
  const i = r.input,
    o = r.output;
  if (
    typeof r.id !== 'number' ||
    typeof r.source !== 'string' ||
    typeof r.modelVersion !== 'string' ||
    typeof r.kind !== 'string' ||
    (!(r.completedAt instanceof Date) && typeof r.completedAt !== 'string') ||
    !Number.isFinite(new Date(r.completedAt).getTime())
  )
    return false;
  if (
    !i ||
    typeof i !== 'object' ||
    !('text' in i) ||
    typeof i.text !== 'string' ||
    ('imageId' in i && i.imageId != null && typeof i.imageId !== 'string')
  )
    return false;
  if (
    !o ||
    typeof o !== 'object' ||
    !('summary' in o) ||
    typeof o.summary !== 'string'
  )
    return false;
  const out: Record<string, unknown> = { ...o };
  return (
    ['findings', 'missingInformation', 'limitations'].every((k) => {
      const v = out[k];
      return Array.isArray(v) && v.every((x) => typeof x === 'string');
    }) &&
    Array.isArray(out.labels) &&
    out.labels.every(
      (x: unknown) =>
        !!x &&
        typeof x === 'object' &&
        'label' in x &&
        typeof x.label === 'string' &&
        'score' in x &&
        typeof x.score === 'number' &&
        'scoreKind' in x &&
        typeof x.scoreKind === 'string',
    )
  );
}
export function aiReportLines(r: PdfData) {
  return [
    `Mã báo cáo AI: ${r.id}`,
    `Thời điểm: ${new Date(r.completedAt).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })} (UTC+7)`,
    `Nguồn: ${r.source} · Phiên bản: ${r.modelVersion}`,
    `Đầu vào (${r.kind}): ${r.input.text}`,
    r.input.imageId ? `Ảnh riêng tư: ${r.input.imageId}` : '',
    `Tóm tắt AI: ${r.output.summary}`,
    ...r.output.findings.map((s: string) => `Ghi nhận AI: ${s}`),
    ...r.output.missingInformation.map(
      (s: string) => `Thông tin còn thiếu: ${s}`,
    ),
    ...r.output.limitations.map((s: string) => `Giới hạn: ${s}`),
    ...r.output.labels.map(
      (s) =>
        `${s.label}: ${s.score} (${s.scoreKind}; không phải xác suất mắc bệnh đã kiểm chứng)`,
    ),
    'Báo cáo hỗ trợ tham khảo, tách biệt kết luận bác sĩ.',
  ].filter(Boolean);
}
@Injectable()
export class AiPdfService {
  constructor(private readonly ai: AiService) {}
  async bytes(id: number, u: Principal): Promise<Buffer> {
    const r = await this.ai.report(id, u);
    if (r.status !== 'SUCCEEDED') throw new AiError('AI_NOT_SUCCESSFUL', 409);
    if (!usable(r)) throw new AiError('AI_NOT_SUCCESSFUL', 409);
    return new Promise((resolve, reject) => {
      const doc = new PDFDocument(),
        chunks: Buffer[] = [];
      doc.on('data', (b: Buffer) => chunks.push(b));
      doc.on('end', () => resolve(Buffer.concat(chunks)));
      doc.on('error', reject);
      doc.font(join(process.cwd(), 'fonts', 'Roboto-regular.ttf'));
      doc.fontSize(18).text('BÁO CÁO AI', { align: 'center' }).moveDown();
      for (const line of aiReportLines(r))
        doc.fontSize(12).text(line).moveDown(0.5);
      doc.end();
    });
  }
}
