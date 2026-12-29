import { DataSource, MigrationInterface, QueryRunner } from 'typeorm';
import { createFollowupDataSource } from '../visits/followup-data-source';
export class ClinicShifts1792886405000 implements MigrationInterface {
  async up(q: QueryRunner) {
    if (
      !(await q.hasTable('followup_recommendation')) ||
      (await q.hasColumn('shiftAssignment', 'clinicManaged'))
    )
      throw new Error('Clinic shifts precondition failed');
    await q.query(
      `ALTER TABLE "shiftAssignment" ADD COLUMN "clinicManaged" boolean NOT NULL DEFAULT false`,
    );
    await q.query(
      `CREATE INDEX clinic_roster_day ON "shiftAssignment"("startTime","doctorId") WHERE "clinicManaged" AND status='ACTIVE'`,
    );
  }
  async down(q: QueryRunner) {
    const managed: unknown = await q.query(
      `SELECT 1 FROM "shiftAssignment" WHERE "clinicManaged" LIMIT 1`,
    );
    if (!Array.isArray(managed) || managed.length)
      throw new Error('Managed shifts exist; rollback refused');
    await q.query('DROP INDEX clinic_roster_day');
    await q.query(`ALTER TABLE "shiftAssignment" DROP COLUMN "clinicManaged"`);
  }
}
export const createClinicDataSource = () =>
  new DataSource({
    ...createFollowupDataSource().options,
    migrations: [ClinicShifts1792886405000],
    migrationsTableName: 'clinic_migrations',
  });
