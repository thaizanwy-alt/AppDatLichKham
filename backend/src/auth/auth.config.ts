// Kiểm điều kiện cấp phiên trước khi nhận yêu cầu đăng nhập.
export function authConfig(env: NodeJS.ProcessEnv = process.env) {
  if (!env.JWT_SECRET || Buffer.byteLength(env.JWT_SECRET, 'utf8') < 32) {
    throw new Error(
      'JWT_SECRET is required and must contain at least 32 bytes.',
    );
  }
  const ttl = Number(env.JWT_ACCESS_TTL_SECONDS ?? '900');
  if (!Number.isInteger(ttl) || ttl < 60 || ttl > 3600) {
    throw new Error(
      'JWT_ACCESS_TTL_SECONDS must be an integer from 60 to 3600.',
    );
  }
  return {
    secret: env.JWT_SECRET,
    ttl,
    issuer: 'smart-healthcare',
    audience: 'smart-healthcare-api',
  };
}
