import { MigrationInterface, QueryRunner } from 'typeorm';
export class LinkedFollowup1792886404000 implements MigrationInterface {
  name = 'LinkedFollowup1792886404000';
  async up(q: QueryRunner) {
    if (
      !(await q.hasTable('visit_migrations')) ||
      !(await q.hasColumn('appointment', 'revision')) ||
      (await q.hasTable('followup_recommendation'))
    )
      throw new Error('Followup migration precondition failed');
    await q.query(
      'ALTER TABLE appointment ADD CONSTRAINT appointment_patient_pair UNIQUE(id,"patientId")',
    );
    await q.query(`CREATE TABLE followup_recommendation (
   id serial PRIMARY KEY, "sourceAppointmentId" integer NOT NULL UNIQUE, "patientId" integer NOT NULL,
   "doctorId" integer NOT NULL REFERENCES doctor(id), "fromDate" date NOT NULL, "toDate" date NOT NULL,
   advice text NOT NULL CHECK(length(btrim(advice)) BETWEEN 1 AND 4000),revision integer NOT NULL DEFAULT 0 CHECK(revision>=0),
   "createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,"updatedAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
   CHECK("fromDate"<="toDate"),UNIQUE(id,"sourceAppointmentId","patientId"),
   FOREIGN KEY("sourceAppointmentId","patientId") REFERENCES appointment(id,"patientId") ON DELETE CASCADE)`);
    await q.query(`ALTER TABLE appointment ADD "followupRecommendationId" integer NULL,ADD "parentAppointmentId" integer NULL,
   ADD "followupRequestKey" varchar(32) NULL,ADD "followupContext" jsonb NULL,
   ADD CONSTRAINT followup_link_check CHECK (
    ("followupRecommendationId" IS NULL AND "parentAppointmentId" IS NULL AND "followupRequestKey" IS NULL AND "followupContext" IS NULL) OR
    ("followupRecommendationId" IS NOT NULL AND "parentAppointmentId" IS NOT NULL AND "parentAppointmentId"<id AND "followupRequestKey" ~ '^[a-f0-9]{32}$' AND "followupRequestKey" IS NOT NULL AND "followupContext" IS NOT NULL)),
   ADD CONSTRAINT followup_link_fk FOREIGN KEY("followupRecommendationId","parentAppointmentId","patientId")
    REFERENCES followup_recommendation(id,"sourceAppointmentId","patientId") ON DELETE CASCADE,
   ADD CONSTRAINT followup_retry_key UNIQUE("followupRecommendationId","followupRequestKey")`);
    await q.query(
      `CREATE UNIQUE INDEX followup_one_active ON appointment("followupRecommendationId") WHERE "followupRecommendationId" IS NOT NULL AND "confirmCondition" IN (0,1,4)`,
    );
    await q.query(`ALTER TABLE patient_notification DROP CONSTRAINT patient_notification_type_check,ALTER COLUMN "eventId" DROP NOT NULL,
   ADD "recommendationId" integer NULL REFERENCES followup_recommendation(id) ON DELETE CASCADE,ADD "recommendationRevision" integer NULL,
   ADD CONSTRAINT notification_kind CHECK(type IN ('CONFIRMED','REJECTED','RESULT_AVAILABLE','FOLLOWUP_PROPOSED')),
   ADD CONSTRAINT notification_source CHECK((type='FOLLOWUP_PROPOSED' AND "eventId" IS NULL AND "recommendationId" IS NOT NULL AND "recommendationRevision" IS NOT NULL) OR (type<>'FOLLOWUP_PROPOSED' AND "eventId" IS NOT NULL AND "recommendationId" IS NULL AND "recommendationRevision" IS NULL)),
   ADD CONSTRAINT followup_notification_once UNIQUE("recommendationId","recommendationRevision")`);
  }
  async down(q: QueryRunner) {
    const rows: unknown = await q.query(
      'SELECT EXISTS(SELECT 1 FROM followup_recommendation) OR EXISTS(SELECT 1 FROM appointment WHERE "followupRecommendationId" IS NOT NULL) AS used',
    );
    const row: unknown = Array.isArray(rows) ? rows[0] : undefined;
    if (
      !row ||
      typeof row !== 'object' ||
      !('used' in row) ||
      row.used !== false
    )
      throw new Error('Rollback refuses to discard followup history');
    await q.query(`ALTER TABLE patient_notification DROP CONSTRAINT followup_notification_once,DROP CONSTRAINT notification_source,DROP CONSTRAINT notification_kind,DROP COLUMN "recommendationId",DROP COLUMN "recommendationRevision",ALTER COLUMN "eventId" SET NOT NULL,
   ADD CONSTRAINT patient_notification_type_check CHECK(type IN ('CONFIRMED','REJECTED','RESULT_AVAILABLE'))`);
    await q.query('DROP INDEX followup_one_active');
    await q.query(
      `ALTER TABLE appointment DROP CONSTRAINT followup_link_fk,DROP CONSTRAINT followup_link_check,DROP CONSTRAINT followup_retry_key,DROP COLUMN "followupRecommendationId",DROP COLUMN "parentAppointmentId",DROP COLUMN "followupRequestKey",DROP COLUMN "followupContext"`,
    );
    await q.query('DROP TABLE followup_recommendation');
    await q.query(
      'ALTER TABLE appointment DROP CONSTRAINT appointment_patient_pair',
    );
  }
}
