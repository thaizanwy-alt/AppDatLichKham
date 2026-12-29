import { DataSource, MigrationInterface, QueryRunner } from 'typeorm';
import { createAiDataSource } from '../ai/ai-data-source';

export class AppointmentPatientImage1792886407000 implements MigrationInterface {
  async up(query: QueryRunner) {
    await this.assertTestDatabase(query);
    await query.query(`
      ALTER TABLE appointment ADD COLUMN "patientImageId" uuid,
      ADD CONSTRAINT appointment_image_patient CHECK ("patientImageId" IS NULL OR "patientId" IS NOT NULL),
      ADD CONSTRAINT appointment_image_owner FOREIGN KEY ("patientImageId", "patientId")
        REFERENCES ai_image(id, "patientId") ON DELETE RESTRICT
    `);
  }

  async down(query: QueryRunner) {
    await this.assertTestDatabase(query);
    const rowsrow: unknown = await query.query(
      'SELECT EXISTS(SELECT 1 FROM appointment WHERE "patientImageId" IS NOT NULL) AS used',
    );
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('used' in row) ||
      typeof row.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (row.used)
      throw new Error('Booking image links exist; rollback refused');
    await query.query(`
      ALTER TABLE appointment DROP CONSTRAINT appointment_image_owner,
      DROP CONSTRAINT appointment_image_patient, DROP COLUMN "patientImageId"
    `);
  }

  private async assertTestDatabase(query: QueryRunner) {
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
      !/^smart_healthcare_auth_test_\d{8}_\d{6}$/.test(row.name) ||
      row.name !== process.env.DB_NAME ||
      row.name !== process.env.SMART_HEALTHCARE_TEST_DATABASE
    )
      throw new Error(
        'Booking image migration requires an explicit test database',
      );
  }
}

export const createBookingImageDataSource = () =>
  new DataSource({
    ...createAiDataSource().options,
    migrations: [AppointmentPatientImage1792886407000],
    migrationsTableName: 'booking_image_migrations',
  });
