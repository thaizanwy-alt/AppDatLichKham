import { MigrationInterface, QueryRunner } from 'typeorm';

// Separate migration set: never run the incompatible historical migration chain.
export class CreateAuthAccounts1792886400000 implements MigrationInterface {
  name = 'CreateAuthAccounts1792886400000';
  async up(q: QueryRunner): Promise<void> {
    if (
      !(await q.hasTable('patient')) ||
      !(await q.hasTable('doctor')) ||
      (await q.hasTable('auth_account'))
    ) {
      throw new Error('Auth migration precondition failed');
    }
    await q.query(`CREATE TABLE "auth_account" (
      "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      "login" varchar(100) NOT NULL UNIQUE,
      "passwordHash" varchar(255) NOT NULL,
      "role" varchar(10) NOT NULL,
      "active" boolean NOT NULL DEFAULT true,
      "patientId" integer UNIQUE REFERENCES "patient"("id") ON DELETE RESTRICT,
      "doctorId" integer UNIQUE REFERENCES "doctor"("id") ON DELETE RESTRICT,
      CONSTRAINT "auth_account_identity" CHECK (
        ("role" = 'PATIENT' AND "patientId" IS NOT NULL AND "doctorId" IS NULL) OR
        ("role" = 'DOCTOR' AND "doctorId" IS NOT NULL AND "patientId" IS NULL) OR
        ("role" = 'ADMIN' AND "patientId" IS NULL AND "doctorId" IS NULL)),
      CONSTRAINT "auth_account_login_normalized" CHECK ("login" = lower("login"))
    )`);
  }
  async down(q: QueryRunner): Promise<void> {
    // Refuse rollback once accounts exist; export/restore planning is required then.
    const rowsrow: unknown = await q.query(
      'SELECT count(*)::int AS count FROM "auth_account"',
    );
    const row: unknown = Array.isArray(rowsrow) ? rowsrow[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('count' in row) ||
      typeof row.count !== 'number'
    )
      throw new Error('Unexpected migration query result');
    if (row.count !== 0)
      throw new Error('Auth rollback refuses to delete existing accounts');
    await q.query('DROP TABLE "auth_account"');
  }
}
