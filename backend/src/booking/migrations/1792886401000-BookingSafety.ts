import { MigrationInterface, QueryRunner } from 'typeorm';

export class BookingSafety1792886401000 implements MigrationInterface {
  name = 'BookingSafety1792886401000';
  async up(q: QueryRunner) {
    if (
      !(await q.hasTable('auth_account')) ||
      !(await q.hasTable('appointment')) ||
      (await q.hasColumn('appointment', 'bookingManaged'))
    )
      throw new Error('Booking migration precondition failed');
    const rowsexisting: unknown = await q.query(
      `SELECT EXISTS(SELECT 1 FROM appointment WHERE "confirmCondition"=-2) AS used`,
    );
    const existing: unknown = Array.isArray(rowsexisting)
      ? rowsexisting[0]
      : undefined;
    if (
      !existing ||
      typeof existing !== 'object' ||
      !('used' in existing) ||
      typeof existing.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (existing.used)
      throw new Error('Cancellation code requires explicit legacy review');
    const rowsconflict: unknown =
      await q.query(`SELECT EXISTS(SELECT 1 FROM appointment a JOIN appointment b ON a.id<b.id
      AND (a."doctorId"=b."doctorId" OR a."patientId"=b."patientId")
      AND tsrange(a."apTime",a."apTime"+interval '15 minutes','[)') && tsrange(b."apTime",b."apTime"+interval '15 minutes','[)')
      WHERE a."confirmCondition" IN (0,1,4) AND b."confirmCondition" IN (0,1,4)) AS busy`);
    const conflict: unknown = Array.isArray(rowsconflict)
      ? rowsconflict[0]
      : undefined;
    if (
      !conflict ||
      typeof conflict !== 'object' ||
      !('busy' in conflict) ||
      typeof conflict.busy !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (conflict.busy)
      throw new Error(
        'Existing overlapping bookings require explicit data review',
      );
    await q.query('CREATE EXTENSION IF NOT EXISTS btree_gist');
    await q.query(
      `ALTER TABLE appointment ADD "bookingManaged" boolean NOT NULL DEFAULT false, ADD "cancelledAt" timestamptz NULL`,
    );
    await q.query(
      `ALTER TABLE appointment ADD CONSTRAINT booking_cancel_state CHECK (("cancelledAt" IS NULL AND "confirmCondition" IS DISTINCT FROM -2) OR ("cancelledAt" IS NOT NULL AND "confirmCondition"=-2))`,
    );
    for (const role of ['doctor', 'patient']) {
      await q.query(`ALTER TABLE appointment ADD CONSTRAINT booking_${role}_no_overlap EXCLUDE USING gist
        ("${role}Id" WITH =, tsrange("apTime","apTime"+interval '15 minutes','[)') WITH &&) WHERE ("confirmCondition" IN (0,1,4))`);
    }
  }
  async down(q: QueryRunner) {
    const rowsrow: unknown = await q.query(
      `SELECT EXISTS(SELECT 1 FROM appointment WHERE "bookingManaged") AS used`,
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
      throw new Error('Rollback refuses to remove managed booking history');
    await q.query(
      `ALTER TABLE appointment DROP CONSTRAINT booking_doctor_no_overlap, DROP CONSTRAINT booking_patient_no_overlap, DROP CONSTRAINT booking_cancel_state, DROP COLUMN "cancelledAt", DROP COLUMN "bookingManaged"`,
    );
    // Keep btree_gist: it may already have been present or be used by another test object.
  }
}
