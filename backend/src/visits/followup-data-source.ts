import { DataSource } from 'typeorm';
import { createVisitDataSource } from './visit-data-source';
import { LinkedFollowup1792886404000 } from './migrations/1792886404000-LinkedFollowup';
export function createFollowupDataSource() {
  return new DataSource({
    ...createVisitDataSource().options,
    migrations: [LinkedFollowup1792886404000],
    migrationsTableName: 'followup_migrations',
  });
}
