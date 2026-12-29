import { randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { HttpException } from '@nestjs/common';

// Standard Node scrypt, with a unique salt and fixed, bounded work parameters.
const options = { N: 131072, r: 8, p: 1, maxmem: 256 * 1024 * 1024 };
let inFlight = 0;
function derive(password: string, salt: Buffer): Promise<Buffer> {
  if (inFlight >= 2) throw new HttpException('Too many requests', 429);
  inFlight++;
  return new Promise((resolve, reject) => {
    scrypt(password, salt, 64, options, (error, key) => {
      inFlight--;
      if (error) reject(error);
      else resolve(key);
    });
  });
}
export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(16);
  const key = await derive(password, salt);
  return `scrypt$131072$8$1$${salt.toString('hex')}$${key.toString('hex')}`;
}
export async function verifyPassword(
  password: string,
  encoded: string,
): Promise<boolean> {
  const match = /^scrypt\$131072\$8\$1\$([a-f0-9]{32})\$([a-f0-9]{128})$/.exec(
    encoded,
  );
  if (!match) return false; // No legacy plaintext fallback.
  const actual = await derive(password, Buffer.from(match[1], 'hex'));
  return timingSafeEqual(actual, Buffer.from(match[2], 'hex'));
}
