import { storageDirectory } from './storage.config';
import { join, resolve } from 'node:path';

describe('private storage scope', () => {
  const original = process.env.STORAGE_ROOT;
  afterEach(() => {
    if (original === undefined) delete process.env.STORAGE_ROOT;
    else process.env.STORAGE_ROOT = original;
  });
  it('uses a database-isolated directory under the explicit data mount', () => {
    process.env.STORAGE_ROOT =
      process.platform === 'win32'
        ? 'D:/CodexTools/storage-test'
        : '/data/private';
    expect(storageDirectory('smart_healthcare_demo_v2', 'ai-images')).toBe(
      resolve(
        join(process.env.STORAGE_ROOT, 'smart_healthcare_demo_v2', 'ai-images'),
      ),
    );
  });
  it('rejects path traversal and relative/source paths', () => {
    expect(() => storageDirectory('../other', 'avatars')).toThrow();
    expect(() => storageDirectory('demo', '../other')).toThrow();
    expect(() => storageDirectory('demo', 'avatars', './private')).toThrow();
    expect(() =>
      storageDirectory('demo', 'avatars', resolve(process.cwd(), 'uploads')),
    ).toThrow();
  });
});
