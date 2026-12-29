import { createHash } from 'node:crypto';
import { demoScope, digestV3, inferLocal, validScores } from './skin-worker';
import { previewSkin, verifiedPreview } from './skin-preview';
jest.mock('./skin-worker', () => ({
  ...jest.requireActual<typeof import('./skin-worker')>('./skin-worker'),
  inferLocal: jest.fn(),
}));
const db = 'smart_healthcare_auth_test_20261228_111501';
const config = {
  DB_NAME: db,
  SMART_HEALTHCARE_TEST_DATABASE: db,
  API_HOST: '0.0.0.0',
  DB_HOST: 'db',
  SMART_HEALTHCARE_CONTAINER_DEMO: '6b',
  NODE_ENV: 'test',
  AI_TEXT_EXTERNAL_ENABLED: '0',
  AI_TEXT_SUMMARY_MODE: 'mock',
  MEDAI_SKIN_DEMO: 'v3',
};

test('Only explicit local demo containers can run the bridge', () => {
  expect(demoScope(config)).toBe('medai65test');
  for (const change of [
    { MEDAI_SKIN_DEMO: '' },
    { DB_NAME: 'other' },
    { NODE_ENV: 'production' },
    { AI_TEXT_EXTERNAL_ENABLED: '1' },
    { SMART_HEALTHCARE_TEST_DATABASE: 'wrong' },
  ]) {
    expect(demoScope({ ...config, ...change })).toBeNull();
  }
});
test('Invalid model output is rejected', () => {
  expect(validScores([0.2, 0.8])).toBe(true);
  for (const values of [[NaN, 0], [1, 1], [-1, 2], [0, 1, 0], null])
    expect(validScores(values)).toBe(false);
});
test('Receipt cannot move between patients, files or outlive its draft', async () => {
  const old = process.env;
  process.env = { ...old, ...config };
  jest.useFakeTimers();
  try {
    const data = Buffer.from('fixture');
    jest.mocked(inferLocal).mockResolvedValueOnce({
      id: 'sample',
      scores: [0.4, 0.6],
      sha: digestV3,
      consistent: false,
      digest: createHash('sha256').update(data).digest('hex'),
    });
    const { ref } = await previewSkin(17, () => Promise.resolve(data));
    expect(verifiedPreview(ref, 17, data).result.consistent).toBe(false);
    expect(() => verifiedPreview(ref, 18, data)).toThrow();
    expect(() => verifiedPreview(ref, 17, Buffer.from('other'))).toThrow();
    jest.advanceTimersByTime(3600001);
    expect(() => verifiedPreview(ref, 17, data)).toThrow();
  } finally {
    process.env = old;
    jest.useRealTimers();
  }
});
