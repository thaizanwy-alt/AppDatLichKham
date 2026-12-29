import { MigrationInterface, QueryRunner } from 'typeorm';
export class ClinicalVisits1792886403000 implements MigrationInterface {
  name = 'ClinicalVisits1792886403000';
  async up(q: QueryRunner) {
    for (const table of ['auth_account', 'appointment', 'profile_migrations'])
      if (!(await q.hasTable(table)))
        throw new Error('Visit migration precondition failed');
    if (
      !(await q.hasColumn('appointment', 'bookingManaged')) ||
      (await q.hasColumn('appointment', 'revision'))
    )
      throw new Error('Visit migration precondition failed');
    for (const table of [
      'encounter',
      'appointment_event',
      'patient_notification',
    ])
      if (await q.hasTable(table))
        throw new Error('Visit table already exists; explicit review required');
    await q.query(
      `ALTER TABLE appointment ADD revision integer NOT NULL DEFAULT 0 CHECK(revision>=0)`,
    );
    await q.query(`CREATE TABLE encounter (
      "appointmentId" integer PRIMARY KEY REFERENCES appointment(id) ON DELETE CASCADE,
      observations text NOT NULL DEFAULT '', conclusion text NOT NULL DEFAULT '', instructions text NOT NULL DEFAULT '',
      "aiReportId" uuid NULL, "finalizedAt" timestamptz NULL, snapshot jsonb NULL,
      CHECK(length(observations)<=10000 AND length(conclusion)<=10000 AND length(instructions)<=10000),
      CHECK("aiReportId" IS NULL),
      CHECK(("finalizedAt" IS NULL AND snapshot IS NULL) OR ("finalizedAt" IS NOT NULL AND snapshot IS NOT NULL AND length(btrim(observations))>0 AND length(btrim(conclusion))>0 AND length(btrim(instructions))>0)))`);
    await q.query(`CREATE TABLE appointment_event (
      id serial PRIMARY KEY, "appointmentId" integer NOT NULL REFERENCES appointment(id) ON DELETE CASCADE,
      "doctorId" integer NOT NULL REFERENCES doctor(id), "fromRevision" integer NOT NULL,
      action varchar(20) NOT NULL CHECK(action IN ('CONFIRMED','REJECTED','DRAFT','RESULT_AVAILABLE')),
      "payloadHash" varchar(64) NOT NULL, reason text NULL, "createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
      UNIQUE("appointmentId","fromRevision"))`);
    await q.query(`CREATE TABLE patient_notification (
      id serial PRIMARY KEY, "patientId" integer NOT NULL REFERENCES patient(id),
      "appointmentId" integer NOT NULL REFERENCES appointment(id) ON DELETE CASCADE,
      "eventId" integer NOT NULL UNIQUE REFERENCES appointment_event(id) ON DELETE CASCADE,
      type varchar(20) NOT NULL CHECK(type IN ('CONFIRMED','REJECTED','RESULT_AVAILABLE')),
      "createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP, "readAt" timestamptz NULL)`);
    await q.query(
      'CREATE INDEX notification_patient_idx ON patient_notification("patientId",id DESC)',
    );
  }
  async down(q: QueryRunner) {
    const rowsused: unknown = await q.query(
      `SELECT EXISTS(SELECT 1 FROM appointment_event) OR EXISTS(SELECT 1 FROM encounter) OR EXISTS(SELECT 1 FROM patient_notification) OR EXISTS(SELECT 1 FROM appointment WHERE revision>0) AS used`,
    );
    const used: unknown = Array.isArray(rowsused) ? rowsused[0] : undefined;
    if (
      !used ||
      typeof used !== 'object' ||
      !('used' in used) ||
      typeof used.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (used.used) throw new Error('Rollback refuses to discard visit history');
    await q.query(
      'DROP TABLE patient_notification,appointment_event,encounter',
    );
    await q.query('ALTER TABLE appointment DROP COLUMN revision');
  }
}
