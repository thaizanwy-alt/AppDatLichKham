import { createAuthDataSource } from '../auth/auth-data-source';
import { DataSource } from 'typeorm';
import { BookingSafety1792886401000 } from './migrations/1792886401000-BookingSafety';
export function createBookingDataSource() {
  return new DataSource({
    ...createAuthDataSource().options,
    migrations: [BookingSafety1792886401000],
    migrationsTableName: 'booking_migrations',
  });
}
