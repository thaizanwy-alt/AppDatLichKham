import { DataSource } from 'typeorm';
import { createProfileDataSource } from '../patient/profile-data-source';
import { ClinicalVisits1792886403000 } from './migrations/1792886403000-ClinicalVisits';
export function createVisitDataSource() {
  return new DataSource({
    ...createProfileDataSource().options,
    migrations: [ClinicalVisits1792886403000],
    migrationsTableName: 'visit_migrations',
  });
}
