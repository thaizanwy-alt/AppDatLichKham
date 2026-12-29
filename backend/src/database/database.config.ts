import { existsSync } from 'node:fs';
import { resolve } from 'node:path';

export interface DatabaseConnectionOptions {
  type: 'postgres';
  host: string;
  port: number;
  username: string;
  password: string;
  database: string;
  synchronize: false;
  migrationsRun: false;
}

// Trong Compose, DB_HOST là tên dịch vụ nội bộ. Thiếu cấu hình phải dừng trước khi kết nối.
export function createDatabaseConnectionOptions(
  env: NodeJS.ProcessEnv = process.env,
): DatabaseConnectionOptions {
  const required = [
    'DB_HOST',
    'DB_PORT',
    'DB_USERNAME',
    'DB_PASSWORD',
    'DB_NAME',
  ] as const;
  const missing = required.filter((key) => !env[key]);
  if (missing.length > 0) {
    throw new Error(
      `Missing required database environment variables: ${missing.join(', ')}`,
    );
  }

  const port = Number(env.DB_PORT);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error(
      'Invalid database configuration: DB_PORT must be an integer from 1 to 65535.',
    );
  }

  return {
    type: 'postgres',
    host: env.DB_HOST!,
    port,
    username: env.DB_USERNAME!,
    password: env.DB_PASSWORD!,
    database: env.DB_NAME!,
    synchronize: false,
    migrationsRun: false,
  };
}

export function getDatabaseConnectionOptions(): DatabaseConnectionOptions {
  if (
    !process.env.DB_NAME ||
    !/^[a-z][a-z0-9_]+$/.test(process.env.DB_NAME) ||
    [
      'dacn_db',
      'postgres',
      'template0',
      'template1',
      'replace_with_explicit_database_name',
    ].includes(process.env.DB_NAME)
  ) {
    throw new Error(
      'Set DB_NAME explicitly before launching. Legacy and system databases are blocked.',
    );
  }
  const envFile = resolve(process.cwd(), '.env');
  if (existsSync(envFile)) {
    try {
      process.loadEnvFile(envFile);
    } catch {
      throw new Error(
        'Unable to load backend/.env. Check its syntax without sharing its contents.',
      );
    }
  }
  return createDatabaseConnectionOptions();
}
