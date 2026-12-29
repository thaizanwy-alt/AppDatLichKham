import { summaryPolicy } from '../ai/summary-policy';
import { demoTransport } from './demo-transport';

const db = 'smart_healthcare_auth_test_20261226_191500';
const env = {
  DB_NAME: db,
  SMART_HEALTHCARE_TEST_DATABASE: db,
  API_HOST: '0.0.0.0',
  DB_HOST: 'db',
  NODE_ENV: 'test',
  SMART_HEALTHCARE_CONTAINER_DEMO: '6b',
  AI_TEXT_SUMMARY_MODE: 'mock',
  AI_TEXT_EXTERNAL_ENABLED: '0',
};

it.each([
  db,
  'smart_healthcare_auth_test_20261228_111501',
  'smart_healthcare_auth_test_20261228_111502',
])('enables only local summaries in %s', (name) => {
  const local = { ...env, DB_NAME: name, SMART_HEALTHCARE_TEST_DATABASE: name };
  expect(demoTransport(name, { ...local, AI_TEXT_EXTERNAL_ENABLED: '1' })).toBe(
    false,
  );
  expect(
    demoTransport(name, { ...local, SMART_HEALTHCARE_TEST_DATABASE: 'other' }),
  ).toBe(false);
  expect(summaryPolicy(name, local)).toEqual({
    mode: 'MOCK',
    sampleMode: 'UNAVAILABLE',
  });
});
it('rejects unlisted demo databases', () => {
  const name = 'smart_healthcare_auth_test_20261228_111503';
  expect(
    demoTransport(name, {
      ...env,
      DB_NAME: name,
      SMART_HEALTHCARE_TEST_DATABASE: name,
    }),
  ).toBe(false);
});
it.each([
  ['DB_HOST', 'host.docker.internal'],
  ['DB_NAME', 'dacn_db'],
  ['SMART_HEALTHCARE_TEST_DATABASE', 'another'],
  ['NODE_ENV', 'production'],
  ['SMART_HEALTHCARE_CONTAINER_DEMO', '1'],
  ['AI_TEXT_SUMMARY_MODE', 'groq'],
  ['AI_TEXT_EXTERNAL_ENABLED', '1'],
])('denies mismatched %s', (key, value) => {
  expect(demoTransport(db, { ...env, [key]: value })).toBe(false);
});
