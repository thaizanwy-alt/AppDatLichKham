import { BadRequestException } from '@nestjs/common';
import sharp from 'sharp';

export const PROOF_MAX_BYTES = 5 * 1024 * 1024;
const jpeg = Buffer.from('ffd8ff', 'hex');
const png = Buffer.from('89504e470d0a1a0a', 'hex');
const pngEnd = Buffer.from('0000000049454e44ae426082', 'hex');

// Check framing and the final cross-reference pointer without rendering the PDF.
// This is a truncation check, not validation of every PDF object or signature.
function hasPdfStructure(bytes: Buffer) {
  if (!/^%PDF-(?:1\.[0-7]|2\.0)[\r\n]/.test(bytes.toString('latin1', 0, 10)))
    return false;
  const tail = bytes.subarray(-2048).toString('latin1');
  const footer = /startxref\s+(\d{1,12})\s+%%EOF\s*$/.exec(tail);
  if (!footer) return false;
  const offset = Number(footer[1]);
  if (offset < 9 || offset >= bytes.length - tail.length + footer.index)
    return false;
  const ref = bytes.toString('latin1', offset, offset + 4096);
  return (
    /^xref\s+\d+\s+\d+\s/.test(ref) ||
    (/^\d+\s+\d+\s+obj\s*<</.test(ref) && /\/Type\s*\/XRef\b/.test(ref))
  );
}

export type StoredProofType = 'application/pdf' | 'image/jpeg' | 'image/png';

export async function normalizeProof(
  bytes?: Buffer,
): Promise<{ bytes: Buffer; contentType: StoredProofType }> {
  if (!bytes?.length || bytes.length > PROOF_MAX_BYTES)
    throw new BadRequestException('Minh chứng trống hoặc vượt quá 5 MB.');
  if (hasPdfStructure(bytes)) return { bytes, contentType: 'application/pdf' };

  const format = bytes.subarray(0, jpeg.length).equals(jpeg)
    ? 'jpeg'
    : bytes.subarray(0, png.length).equals(png) && bytes.includes(pngEnd)
      ? 'png'
      : bytes.length >= 12 &&
          bytes.toString('ascii', 0, 4) === 'RIFF' &&
          bytes.toString('ascii', 8, 12) === 'WEBP'
        ? 'webp'
        : null;
  if (format) {
    try {
      const image = sharp(bytes, {
        limitInputPixels: 16000000,
        failOn: 'error',
      });
      const meta = await image.metadata();
      if (
        meta.format === format &&
        meta.width &&
        meta.height &&
        (meta.pages ?? 1) === 1
      ) {
        await image.stats();
        if (format === 'webp') {
          // R4 DB constraint doctor_credential_proofType_check allows PDF/JPEG/PNG.
          const pngBytes = await sharp(bytes, {
            limitInputPixels: 16000000,
            failOn: 'error',
          })
            .rotate()
            .png()
            .toBuffer();
          if (pngBytes.length <= PROOF_MAX_BYTES) {
            return { bytes: pngBytes, contentType: 'image/png' };
          }
          for (const quality of [90, 80, 70]) {
            const jpgBytes = await sharp(bytes, {
              limitInputPixels: 16000000,
              failOn: 'error',
            })
              .rotate()
              .flatten({ background: '#ffffff' })
              .jpeg({ quality })
              .toBuffer();
            if (jpgBytes.length <= PROOF_MAX_BYTES) {
              return { bytes: jpgBytes, contentType: 'image/jpeg' };
            }
          }
          const resizedJpg = await sharp(bytes, {
            limitInputPixels: 16000000,
            failOn: 'error',
          })
            .rotate()
            .resize(2400, 2400, { fit: 'inside', withoutEnlargement: true })
            .flatten({ background: '#ffffff' })
            .jpeg({ quality: 82 })
            .toBuffer();
          if (resizedJpg.length <= PROOF_MAX_BYTES) {
            return { bytes: resizedJpg, contentType: 'image/jpeg' };
          }
          throw new Error('Converted WebP exceeds limit');
        }
        return {
          bytes,
          contentType: format === 'jpeg' ? 'image/jpeg' : 'image/png',
        };
      }
    } catch {
      // Return a stable error instead of leaking decoder diagnostics.
    }
  }
  throw new BadRequestException('Chọn tệp JPEG, PNG, WebP hoặc PDF hợp lệ.');
}

export async function proofContentType(bytes?: Buffer) {
  return (await normalizeProof(bytes)).contentType;
}
