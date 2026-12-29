import { AdminImageResearchService } from './admin-image-research';
import { ServiceUnavailableException, NotFoundException } from '@nestjs/common';
const mockExec = jest.fn();
jest.mock('node:child_process', () => ({
  execFile: Object.assign(jest.fn(), {
    [Symbol.for('nodejs.util.promisify.custom')]: (...args: unknown[]) =>
      mockExec(...args) as Promise<unknown>,
  }),
}));
describe('synthetic research transport only', () => {
  const original = process.env;
  let service: AdminImageResearchService;
  beforeEach(() => {
    process.env = {
      ...original,
      AI_IMAGE_RESEARCH_ROOT: process.cwd(),
      AI_IMAGE_RESEARCH_PYTHON: process.execPath,
    };
    mockExec.mockReset();
    service = new AdminImageResearchService();
  });
  afterEach(() => {
    process.env = original;
  });
  const id = 'synthetic-ring';
  it('blocks arbitrary paths before spawn', async () => {
    await expect(service.predict('../image')).rejects.toThrow(
      NotFoundException,
    );
    expect(mockExec).not.toHaveBeenCalled();
  });
  it('requires absolute configuration', async () => {
    process.env.AI_IMAGE_RESEARCH_ROOT = 'relative';
    await expect(service.predict(id)).rejects.toThrow(
      ServiceUnavailableException,
    );
    expect(mockExec).not.toHaveBeenCalled();
  });
  it.each([
    'bad json',
    '{}',
    '{"scores":[1,1],"preview":"AA=="}',
    '{"scores":[0,1],"preview":"AA=="}',
  ])('rejects invalid output %s', async (stdout) => {
    mockExec.mockResolvedValue({ stdout });
    await expect(service.predict(id)).rejects.toThrow(
      ServiceUnavailableException,
    );
  });
  it('limits concurrency, sanitizes timeout and releases lock', async () => {
    let fail!: (e: Error) => void;
    mockExec.mockReturnValueOnce(
      new Promise((_, reject) => {
        fail = reject;
      }),
    );
    const pending = service.predict(id);
    await expect(service.predict(id)).rejects.toMatchObject({ status: 429 });
    fail(Object.assign(new Error('private location'), { killed: true }));
    await expect(pending).rejects.toMatchObject({
      status: 503,
      message: expect.not.stringContaining('private') as unknown,
    });
    mockExec.mockResolvedValue({
      stdout: JSON.stringify({ scores: [0.2, 0.8], preview: 'iVBORw0KGgo=' }),
    });
    expect(await service.predict(id)).toMatchObject({
      app_activation_allowed: false,
      predictedLabel: 'Psoriasis',
    });
    expect(mockExec).toHaveBeenCalledTimes(2);
    const options = (mockExec.mock.calls as unknown[][])[0][2] as {
      env: NodeJS.ProcessEnv;
      timeout: number;
    };
    expect(options.timeout).toBe(90000);
    expect(options.env.DB_PASSWORD).toBeUndefined();
  });
});
