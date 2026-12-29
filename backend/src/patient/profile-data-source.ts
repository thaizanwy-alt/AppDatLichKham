import { DataSource } from 'typeorm';
import { createBookingDataSource } from '../booking/booking-data-source';
import { PatientInsurance1792886402000 } from './migrations/1792886402000-PatientInsurance';
export function createProfileDataSource() {
  return new DataSource({
    ...createBookingDataSource().options,
    migrations: [PatientInsurance1792886402000],
    migrationsTableName: 'profile_migrations',
  });
}
