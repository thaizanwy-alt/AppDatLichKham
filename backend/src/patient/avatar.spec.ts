import sharp from 'sharp';
import {
  AVATAR_MAX_BYTES,
  AvatarError,
  normalizeAvatar,
} from './avatar.service';

describe('avatar decoding', () => {
  it.each(['png', 'jpeg', 'webp'] as const)(
    'decodes real %s, re-encodes JPEG and strips metadata',
    async (format) => {
      const input = await sharp({
        create: { width: 16, height: 24, channels: 3, background: '#3498db' },
      })
        .withMetadata({ orientation: 6 })
        .toFormat(format)
        .toBuffer();
      const output = await normalizeAvatar(input);
      const meta = await sharp(output).metadata();
      expect(meta.format).toBe('jpeg');
      expect(meta.width).toBeLessThanOrEqual(512);
      expect(meta.height).toBeLessThanOrEqual(512);
      expect(meta.exif).toBeUndefined();
    },
  );
  it('rejects unsupported bytes, corrupt signature, empty and oversized data', async () => {
    await expect(normalizeAvatar(Buffer.from('<svg/>'))).rejects.toMatchObject({
      response: { code: 'AVATAR_FORMAT' },
    });
    await expect(
      normalizeAvatar(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])),
    ).rejects.toBeInstanceOf(AvatarError);
    await expect(normalizeAvatar()).rejects.toBeInstanceOf(AvatarError);
    await expect(
      normalizeAvatar(Buffer.alloc(AVATAR_MAX_BYTES + 1)),
    ).rejects.toMatchObject({ response: { code: 'AVATAR_TOO_LARGE' } });
  });
});
