export function trustProxySetting(
  env: NodeJS.ProcessEnv = process.env,
): boolean | number | string {
  const raw = env.TRUST_PROXY?.trim();
  if (raw) {
    if (raw === 'false' || raw === '0') return false;
    if (raw === 'true') return true;
    if (/^[1-9]\d*$/.test(raw)) return Number(raw);
    return raw;
  }
  if (env.SMART_HEALTHCARE_CONTAINER_DEMO === '6b') {
    return 'loopback, uniquelocal';
  }
  return 'loopback';
}
