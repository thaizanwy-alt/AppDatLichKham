import { MigrationInterface, QueryRunner } from 'typeorm';
export class PatientInsurance1792886402000 implements MigrationInterface {
  name = 'PatientInsurance1792886402000';
  async up(q: QueryRunner) {
    if (
      !(await q.hasTable('auth_account')) ||
      !(await q.hasColumn('appointment', 'bookingManaged')) ||
      (await q.hasColumn('patient', 'hasBhyt'))
    )
      throw Error('Profile migration precondition failed');
    await q.query('ALTER TABLE patient ADD "hasBhyt" boolean NULL');
  }
  async down(q: QueryRunner) {
    const rowsrow: unknown = await q.query(
      'SELECT EXISTS(SELECT 1 FROM patient WHERE "hasBhyt" IS NOT NULL) AS used',
    );
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('used' in row) ||
      typeof row.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (row.used) throw Error('Refuse to discard insurance declarations');
    await q.query('ALTER TABLE patient DROP COLUMN "hasBhyt"');
  }
}
