import { Socket, connect } from 'node:net';
import { inferLocal, demoScope } from './skin-worker';

jest.mock('node:net', () => ({
  ...jest.requireActual<typeof import('node:net')>('node:net'),
  connect: jest.fn(),
}));

test('QA55 only accepts the matching isolated demo and releases the worker after a stall', async () => {
  const old = process.env;
  const db = 'smart_healthcare_auth_test_20261228_193555';
  process.env = {
    ...old,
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
  try {
    expect(demoScope()).toBe('medai55qa');
    const qa56 = 'smart_healthcare_auth_test_20261229_032356';
    expect(demoScope({ ...process.env, DB_NAME: qa56 })).toBeNull();
    expect(
      demoScope({
        ...process.env,
        DB_NAME: qa56,
        SMART_HEALTHCARE_TEST_DATABASE: qa56,
      }),
    ).toBe('medai56qa');
    expect(
      demoScope({ ...process.env, AI_TEXT_EXTERNAL_ENABLED: '1' }),
    ).toBeNull();
    expect(
      demoScope({ ...process.env, SMART_HEALTHCARE_TEST_DATABASE: 'other' }),
    ).toBeNull();
    const s = new Socket();
    const configured = jest.spyOn(s, 'setTimeout');
    jest.mocked(connect).mockReturnValueOnce(s);
    const first = inferLocal(Buffer.from('synthetic'));
    await expect(inferLocal(Buffer.from('concurrent'))).rejects.toMatchObject({
      status: 429,
    });
    expect(configured.mock.calls[0][0]).toBe(9000);
    s.emit('timeout');
    await expect(first).rejects.toMatchObject({ status: 503 });
    const other = new Socket();
    jest.mocked(connect).mockReturnValueOnce(other);
    const retry = inferLocal(Buffer.from('retry'));
    other.emit('data', 'not-json');
    other.destroy();
    await expect(retry).rejects.toMatchObject({ status: 503 });
    expect(connect).toHaveBeenCalledTimes(2);
  } finally {
    process.env = old;
  }
});
