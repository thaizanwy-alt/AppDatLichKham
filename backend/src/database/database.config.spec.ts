import { createDatabaseConnectionOptions } from './database.config';

describe('database connection configuration', () => {
  const completeEnvironment: NodeJS.ProcessEnv = {
    DB_HOST: '127.0.0.1',
    DB_PORT: '5433',
    DB_USERNAME: 'synthetic_user',
    DB_PASSWORD: 'synthetic_secret',
    DB_NAME: 'synthetic_database',
  };

  it('uses explicit environment values without enabling schema changes', () => {
    expect(createDatabaseConnectionOptions(completeEnvironment)).toEqual({
      type: 'postgres',
      host: '127.0.0.1',
      port: 5433,
      username: 'synthetic_user',
      password: 'synthetic_secret',
      database: 'synthetic_database',
      synchronize: false,
      migrationsRun: false,
    });
  });

  it('rejects missing required values without including provided secret values', () => {
    expect(() =>
      createDatabaseConnectionOptions({
        ...completeEnvironment,
        DB_PASSWORD: undefined,
      }),
    ).toThrow('DB_PASSWORD');
    try {
      createDatabaseConnectionOptions({
        ...completeEnvironment,
        DB_PASSWORD: undefined,
      });
    } catch (error) {
      expect(String(error)).not.toContain('synthetic_secret');
    }
  });

  it('rejects an invalid port', () => {
    expect(() =>
      createDatabaseConnectionOptions({
        ...completeEnvironment,
        DB_PORT: '5432x',
      }),
    ).toThrow('DB_PORT');
  });
});
