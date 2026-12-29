import { DataSource, MigrationInterface, QueryRunner } from 'typeorm';
import { createBookingImageDataSource } from '../booking/booking-image-data-source';

export class AdminManagement1792886408000 implements MigrationInterface {
  private async verifyTarget(query: QueryRunner) {
    const rowsrow: unknown = await query.query(
      'SELECT current_database() AS name',
    );
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('name' in row) ||
      typeof row.name !== 'string'
    )
      throw new Error('Unexpected migration query result');
    if (
      row.name !== 'smart_healthcare_auth_test_20261025_010000' ||
      row.name !== process.env.DB_NAME ||
      row.name !== process.env.SMART_HEALTHCARE_TEST_DATABASE
    ) {
      throw new Error('Admin migration requires the approved test database');
    }
  }

  async up(query: QueryRunner) {
    await this.verifyTarget(query);
    const rowsrow: unknown = await query.query(
      "SELECT count(*)::int AS total FROM auth_account WHERE role='ADMIN'",
    );
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('total' in row) ||
      typeof row.total !== 'number'
    )
      throw new Error('Unexpected migration query result');
    if (row.total > 1)
      throw new Error('Multiple Admin accounts require manual review');
    await query.query(
      "CREATE UNIQUE INDEX auth_account_single_admin ON auth_account (role) WHERE role='ADMIN'",
    );
    await query.query(
      'ALTER TABLE doctor ADD COLUMN "archivedAt" timestamptz NULL',
    );
    await query.query(`CREATE TABLE doctor_credential (
      id serial PRIMARY KEY, "doctorId" integer NOT NULL REFERENCES doctor(id) ON DELETE RESTRICT,
      kind text NOT NULL CHECK (kind IN ('DEGREE','CERTIFICATE')),
      title varchar(200) NOT NULL, issuer varchar(200), "issuedOn" date,
      "isPublic" boolean NOT NULL DEFAULT false,
      "proofType" text CHECK ("proofType" IN ('application/pdf','image/jpeg','image/png')),
      proof bytea,
      CHECK (("proofType" IS NULL) = (proof IS NULL)),
      CHECK (proof IS NULL OR octet_length(proof) BETWEEN 1 AND 5242880)
    )`);
    await query.query(
      'CREATE INDEX doctor_credential_doctor ON doctor_credential ("doctorId", id)',
    );
  }

  async down(query: QueryRunner) {
    await this.verifyTarget(query);
    const rowsrow: unknown =
      await query.query(`SELECT EXISTS(SELECT 1 FROM doctor_credential)
      OR EXISTS(SELECT 1 FROM doctor WHERE "archivedAt" IS NOT NULL) AS used`);
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('used' in row) ||
      typeof row.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (row.used)
      throw new Error('Rollback would discard Admin management data');
    await query.query('DROP TABLE doctor_credential');
    await query.query('ALTER TABLE doctor DROP COLUMN "archivedAt"');
    await query.query('DROP INDEX auth_account_single_admin');
  }
}

export const createAdminDataSource = () =>
  new DataSource({
    ...createBookingImageDataSource().options,
    migrations: [AdminManagement1792886408000],
    migrationsTableName: 'admin_management_migrations',
  });
