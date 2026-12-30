import { storageDirectory } from '../database/storage.config';
import { HttpException, Injectable, NotFoundException } from '@nestjs/common';
import { DataSource } from 'typeorm';
import { randomBytes } from 'node:crypto';
import { mkdir, readFile, unlink, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import sharp from 'sharp';
import { PatientEntity } from './entities/patient.entity';

export const AVATAR_MAX_BYTES = 2 * 1024 * 1024;
const keyPattern = /^[a-f0-9]{32}\.jpg$/;
export class AvatarError extends HttpException {
  constructor(code: string, status = 400) {
    super({ statusCode: status, code }, status);
  }
}
// Giải mã trước khi lưu để không dựa vào đuôi tệp do thiết bị gửi.
export async function normalizeAvatar(bytes?: Buffer): Promise<Buffer> {
  if (!bytes?.length) throw new AvatarError('AVATAR_INVALID');
  if (bytes.length > AVATAR_MAX_BYTES)
    throw new AvatarError('AVATAR_TOO_LARGE', 413);
  const format = bytes
    .subarray(0, 8)
    .equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
    ? 'png'
    : bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
      ? 'jpeg'
      : bytes.toString('ascii', 0, 4) === 'RIFF' &&
          bytes.toString('ascii', 8, 12) === 'WEBP'
        ? 'webp'
        : null;
  if (!format) throw new AvatarError('AVATAR_FORMAT', 415);
  try {
    const image = sharp(bytes, {
      limitInputPixels: 16000000,
      failOn: 'error',
    });
    const meta = await image.metadata();
    if (
      meta.format !== format ||
      !meta.width ||
      !meta.height ||
      (meta.pages ?? 1) > 1
    )
      throw new Error('Unsupported image');
    // Fully decode and re-encode; strip metadata, correct EXIF orientation.
    return await image
      .rotate()
      .resize(512, 512, { fit: 'cover', withoutEnlargement: true })
      .flatten({ background: '#ffffff' })
      .jpeg({ quality: 85 })
      .toBuffer();
  } catch {
    throw new AvatarError('AVATAR_INVALID');
  }
}

@Injectable()
export class AvatarService {
  private readonly root: string;
  private inFlight = 0;
  constructor(private readonly db: DataSource) {
    const name = String(db.options.database);
    if (!/^[A-Za-z0-9_]+$/.test(name))
      throw new Error('Invalid avatar database scope');
    this.root = storageDirectory(
      name,
      'avatars',
      process.env.AVATAR_STORAGE_DIR,
    );
  }
  private reference(id: number, key: string) {
    return `/patient/${id}/avatar/${key}`;
  }
  private ownedKey(id: number, reference: unknown): string | null {
    if (typeof reference !== 'string') return null;
    const key = reference.slice(this.reference(id, '').length);
    return reference.startsWith(this.reference(id, '')) && keyPattern.test(key)
      ? key
      : null;
  }
  // Quản lý ảnh bằng tham chiếu của chủ hồ sơ thay vì nhận đường dẫn máy khách.
  async save(id: number, bytes?: Buffer) {
    if (this.inFlight >= 2) throw new AvatarError('AVATAR_BUSY', 429);
    this.inFlight++;
    let created: string | undefined;
    let committed = false;
    try {
      const encoded = await normalizeAvatar(bytes);
      const key = `${randomBytes(16).toString('hex')}.jpg`;
      await mkdir(this.root, { recursive: true });
      await writeFile(join(this.root, key), encoded, { flag: 'wx' });
      created = key;
      const previous = await this.db.transaction(async (manager) => {
        const p = await manager.findOne(PatientEntity, {
          where: { id },
          lock: { mode: 'pessimistic_write' },
        });
        if (!p) throw new NotFoundException('Resource not found');
        await manager.update(
          PatientEntity,
          { id },
          { avatar: this.reference(id, key) },
        );
        return this.ownedKey(id, p.avatar);
      });
      committed = true;
      // Only remove the previously managed avatar of this patient, never legacy paths.
      if (previous) await unlink(join(this.root, previous)).catch(() => {});
    } catch (e) {
      if (created && !committed)
        await unlink(join(this.root, created)).catch(() => {});
      if (e instanceof HttpException) throw e;
      throw new AvatarError('AVATAR_UNAVAILABLE', 503);
    } finally {
      this.inFlight--;
    }
  }
  // Chỉ phục vụ ảnh trong kho được quản lý sau khi kiểm tham chiếu.
  async read(id: number, key: string) {
    if (!keyPattern.test(key))
      throw new NotFoundException('Resource not found');
    const p = await this.db
      .getRepository(PatientEntity)
      .findOne({ where: { id }, select: { id: true, avatar: true } });
    if (!p || p.avatar !== this.reference(id, key))
      throw new NotFoundException('Resource not found');
    try {
      return await readFile(join(this.root, key));
    } catch {
      throw new NotFoundException('Resource not found');
    }
  }
}
