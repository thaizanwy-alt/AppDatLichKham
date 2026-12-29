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

export async function proofContentType(bytes?: Buffer) {
  if (!bytes?.length || bytes.length > PROOF_MAX_BYTES)
    throw new BadRequestException('Minh chứng trống hoặc vượt quá 5 MB.');
  if (hasPdfStructure(bytes)) return 'application/pdf';

  const format = bytes.subarray(0, jpeg.length).equals(jpeg)
    ? 'jpeg'
    : bytes.subarray(0, png.length).equals(png) &&
        bytes.subarray(-pngEnd.length).equals(pngEnd)
      ? 'png'
      : null;
  if (format) {
    try {
      const image = sharp(bytes, {
        limitInputPixels: 16000000,
        failOn: 'warning',
      });
      const meta = await image.metadata();
      if (meta.format === format && (meta.pages ?? 1) === 1) {
        await image.stats();
        return 'image/' + format;
      }
    } catch {
      // Return a stable error instead of leaking decoder diagnostics.
    }
  }
  throw new BadRequestException('Chọn tệp JPEG, PNG hoặc PDF hợp lệ.');
}
