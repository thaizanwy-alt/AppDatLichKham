import { MigrationInterface, QueryRunner } from 'typeorm';

export class AppointmentWorkflow1798156800000 implements MigrationInterface {
  async up(r: QueryRunner) {
    await r.query(`
      ALTER TABLE appointment
        ADD COLUMN "checkedInAt" timestamptz,
        ADD COLUMN "startedAt" timestamptz,
        ADD COLUMN "missedAt" timestamptz,
        ADD CONSTRAINT visit_sequence CHECK (
          ("checkedInAt" IS NULL OR ("confirmCondition" IN (1,4,2) AND "missedAt" IS NULL))
          AND ("startedAt" IS NULL OR ("checkedInAt" IS NOT NULL AND "startedAt">="checkedInAt" AND "startedAt">=("apTime" AT TIME ZONE 'Asia/Ho_Chi_Minh')))
          AND ("missedAt" IS NULL OR "confirmCondition"=3)
        );
      ALTER TABLE appointment_event DROP CONSTRAINT appointment_event_action_check,
        ADD COLUMN "actorPatientId" integer REFERENCES patient(id),
        ADD COLUMN "beforeSlot" jsonb, ADD COLUMN "afterSlot" jsonb,
        ADD CONSTRAINT appointment_event_action_check CHECK (action IN
          ('CONFIRMED','REJECTED','DRAFT','RESULT_AVAILABLE','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED','UPDATED')),
        ADD CONSTRAINT appointment_actor CHECK (("actorPatientId" IS NOT NULL) = (action IN ('CANCELLED','RESCHEDULED','UPDATED')));
      ALTER TABLE patient_notification DROP CONSTRAINT notification_kind,
        ADD CONSTRAINT notification_kind CHECK (type IN
          ('CONFIRMED','REJECTED','RESULT_AVAILABLE','FOLLOWUP_PROPOSED','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED'));
      CREATE INDEX active_doctor_encounters ON appointment ("doctorId") WHERE "startedAt" IS NOT NULL AND "confirmCondition" IN (1,4);
    `);
  }
  down(): Promise<void> {
    return Promise.reject(
      new Error(
        'Restore a verified backup into a separate database to preserve workflow history',
      ),
    );
  }
}
