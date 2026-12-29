import { isAbsolute, join, parse, resolve, sep } from 'node:path';

/** Private data stays outside source, with an explicit mounted root on Linux. */
// Tách kho tệp theo mục đích dưới thư mục dữ liệu của máy chủ.
export function storageDirectory(
  database: string,
  kind: string,
  directory?: string,
) {
  if (!/^[A-Za-z0-9_]+$/.test(database) || !/^[a-z-]+$/.test(kind)) {
    throw new Error('Invalid storage scope');
  }
  const root =
    process.env.STORAGE_ROOT ??
    (process.platform === 'win32'
      ? 'D:/CodexTools/smart-healthcare-data'
      : undefined);
  if (!directory && !root)
    throw new Error('Set an absolute STORAGE_ROOT for private files');
  const configured = directory ?? join(root!, database, kind);
  if (!isAbsolute(configured))
    throw new Error('Private storage must be absolute');
  const folder = resolve(configured);
  const workspace = resolve(process.cwd(), '..');
  const compare = (value: string) =>
    process.platform === 'win32' ? value.toLowerCase() : value;
  if (
    compare(folder) === compare(workspace) ||
    compare(folder).startsWith(compare(workspace + sep)) ||
    (process.platform === 'win32' &&
      parse(folder).root.toLowerCase() !== 'd:\\')
  ) {
    throw new Error(
      'Private storage must be outside source and use D on Windows',
    );
  }
  return folder;
}
