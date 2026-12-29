import { demoTransport } from './demo-transport';
describe('explicit container demo transport', () => {
  const env = {
    API_HOST: '0.0.0.0',
    DB_NAME: 'smart_healthcare_demo_v2',
    SMART_HEALTHCARE_TEST_DATABASE: 'smart_healthcare_demo_v2',
    SMART_HEALTHCARE_CONTAINER_DEMO: '1',
    AI_TEXT_SUMMARY_MODE: 'mock',
  };
  it('allows the isolated synthetic mock demo and keeps all other scopes closed', () => {
    expect(demoTransport('smart_healthcare_demo_v2', env)).toBe(true);
    expect(
      demoTransport('dacn_db', {
        ...env,
        DB_NAME: 'dacn_db',
        SMART_HEALTHCARE_TEST_DATABASE: 'dacn_db',
      }),
    ).toBe(false);
    expect(
      demoTransport('smart_healthcare_demo_v2', {
        ...env,
        SMART_HEALTHCARE_CONTAINER_DEMO: undefined,
      }),
    ).toBe(false);
    expect(
      demoTransport('smart_healthcare_demo_v2', {
        ...env,
        AI_TEXT_SUMMARY_MODE: 'groq',
      }),
    ).toBe(false);
  });
});
