import {
  BadRequestException,
  ConflictException,
  NotFoundException,
} from '@nestjs/common';
import PDFDocument from 'pdfkit';
import sharp from 'sharp';
import type { DataSource, EntityManager } from 'typeorm';
import { AdminService } from './admin.service';
import {
  PROOF_MAX_BYTES,
  normalizeProof,
  proofContentType,
} from './credential-proof';

function demoPdf() {
  return new Promise<Buffer>((resolve, reject) => {
    const doc = new PDFDocument();
    const chunks: Buffer[] = [];
    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('error', reject);
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.text('QA').end();
  });
}

function service(doctor: { archived: string | null } | undefined) {
  const query = jest
    .fn()
    .mockResolvedValueOnce([{ ready: true }])
    .mockResolvedValueOnce(doctor ? [doctor] : [])
    .mockResolvedValue([]);
  const transaction = jest.fn(
    (write: (manager: EntityManager) => Promise<unknown>) =>
      write({ query } as unknown as EntityManager),
  );
  const admin = new AdminService({ transaction } as unknown as DataSource);
  return { admin, query, transaction };
}

describe('admin credential proof', () => {
  it.each(['jpeg', 'png'] as const)(
    'decodes %s and rejects a partial file before writing',
    async (format) => {
      const bytes = await sharp({
        create: { width: 32, height: 32, channels: 3, background: '#238890' },
      })
        .toFormat(format)
        .toBuffer();
      expect(await proofContentType(bytes)).toBe('image/' + format);
      const { admin, transaction } = service({ archived: null });
      await expect(
        admin.setProof(1, 2, { buffer: bytes.subarray(0, -16) }),
      ).rejects.toBeInstanceOf(BadRequestException);
      expect(transaction).not.toHaveBeenCalled();
    },
  );

  it('accepts a generated PDF and rejects missing or invalid final references', async () => {
    const pdf = await demoPdf();
    expect(await proofContentType(pdf)).toBe('application/pdf');
    const wrong = Buffer.from(
      pdf.toString('latin1').replace(/startxref\s+\d+/, 'startxref\n0'),
      'latin1',
    );
    for (const file of [
      pdf.subarray(0, 12),
      pdf.subarray(0, -15),
      wrong,
      Buffer.alloc(PROOF_MAX_BYTES + 1),
      undefined,
    ]) {
      await expect(proofContentType(file)).rejects.toBeInstanceOf(
        BadRequestException,
      );
    }
  });

  it('preserves the original bytes and scopes writes to the owning doctor and credential', async () => {
    const { admin, query } = service({ archived: null });
    const pdf = await demoPdf();
    await expect(admin.setProof(5, 4, { buffer: pdf })).rejects.toBeInstanceOf(
      NotFoundException,
    );
    expect(query).toHaveBeenNthCalledWith(
      2,
      expect.stringContaining('FOR NO KEY UPDATE'),
      [5],
    );
    expect(query).toHaveBeenLastCalledWith(
      expect.stringContaining('WHERE "doctorId"=$1 AND id=$2'),
      [5, 4, pdf, 'application/pdf'],
    );
  });

  it('rejects all credential changes after archival, including valid replacement files', async () => {
    const dto = { kind: 'DEGREE' as const, title: 'QA', isPublic: false };
    const buffer = await demoPdf();
    for (const change of [
      (s: AdminService) => s.createCredential(1, dto),
      (s: AdminService) => s.updateCredential(1, 2, dto),
      (s: AdminService) => s.deleteCredential(1, 2),
      (s: AdminService) => s.setProof(1, 2, { buffer }),
      (s: AdminService) => s.removeProof(1, 2),
    ]) {
      const { admin, query } = service({ archived: '2026-12-26' });
      await expect(change(admin)).rejects.toBeInstanceOf(ConflictException);
      expect(query).toHaveBeenCalledTimes(2);
    }
  });

  it('accepts RGBA PNG with trailing bytes and converts static WebP to R4-safe PNG', async () => {
    const rgbaPng = await sharp({
      create: {
        width: 24,
        height: 24,
        channels: 4,
        background: { r: 20, g: 130, b: 120, alpha: 0.5 },
      },
    })
      .png()
      .toBuffer();
    const trailingPng = Buffer.concat([rgbaPng, Buffer.from([0, 0, 0, 0])]);
    expect(await proofContentType(trailingPng)).toBe('image/png');

    const webp = await sharp({
      create: { width: 24, height: 24, channels: 3, background: '#127788' },
    })
      .webp()
      .toBuffer();
    const normalized = await normalizeProof(webp);
    expect(normalized.contentType).toBe('image/png');
    expect((await sharp(normalized.bytes).metadata()).format).toBe('png');

    await expect(normalizeProof(webp.subarray(0, -12))).rejects.toBeInstanceOf(
      BadRequestException,
    );
  });

  it('returns 404 for an unknown doctor before altering a credential', async () => {
    const { admin, query } = service(undefined);
    await expect(admin.removeProof(1, 2)).rejects.toBeInstanceOf(
      NotFoundException,
    );
    expect(query).toHaveBeenCalledTimes(2);
  });
});
