import { MigrationInterface, QueryRunner } from 'typeorm';
export class CareTransfer1798329600000 implements MigrationInterface {
  async up(q: QueryRunner) {
    const kinds =
      "'PAUSE','RESUME','HAND_REQUEST','HAND_OFFER','HAND_CONSENT','HAND_OTHER','HAND_SUPPORT','HAND_DECLINE','HAND_ACCEPT','HAND_CLOSE','HAND_WITHDRAW','HAND_LOCK'";
    await q.query(`
ALTER TABLE appointment ADD COLUMN care text CHECK(care IN ('PAUSED','REQUEST','PATIENT','DOCTOR','SUPPORT','CLOSED')),
ADD COLUMN target int REFERENCES doctor(id), ADD COLUMN "careUpdated" timestamptz, ADD COLUMN "pausedAt" timestamptz,
ADD CONSTRAINT care_pair CHECK ((target IS NOT NULL)=(coalesce(care,'') IN ('PATIENT','DOCTOR')) AND (target IS NULL OR target<>"doctorId")),
ADD CONSTRAINT care_state CHECK(care IS NULL OR ("checkedInAt" IS NOT NULL AND "confirmCondition" IN(1,4) AND (care!='PAUSED' OR "startedAt" IS NOT NULL)));
CREATE INDEX care_queue ON appointment(care,target) WHERE care IS NOT NULL;
CREATE UNIQUE INDEX one_incoming ON appointment(target) WHERE target IS NOT NULL;
ALTER TABLE appointment DROP CONSTRAINT booking_doctor_no_overlap,DROP CONSTRAINT booking_patient_no_overlap;
ALTER TABLE appointment ADD CONSTRAINT booking_doctor_no_overlap EXCLUDE USING gist ("doctorId" WITH =, tsrange("apTime","apTime"+interval '15 minutes') WITH &&) WHERE ("confirmCondition" IN(0,1,4) AND care IS DISTINCT FROM 'CLOSED'),
ADD CONSTRAINT booking_patient_no_overlap EXCLUDE USING gist ("patientId" WITH =, tsrange("apTime","apTime"+interval '15 minutes') WITH &&) WHERE ("confirmCondition" IN(0,1,4) AND care IS DISTINCT FROM 'CLOSED');
ALTER TABLE appointment_reassignment ALTER COLUMN leave_id DROP NOT NULL;
ALTER TABLE coordination_history ALTER COLUMN leave_id DROP NOT NULL;
ALTER TABLE appointment_event ADD COLUMN actor uuid REFERENCES auth_account,ADD COLUMN "nextDoctor" int REFERENCES doctor,
 DROP CONSTRAINT appointment_event_action_check,ADD CONSTRAINT appointment_event_action_check CHECK(action IN ('CONFIRMED','REJECTED','DRAFT','RESULT_AVAILABLE','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED','UPDATED','LEAVE_IMPACT','NEW_OFFER','OFFER_REVOKED','OTHER_REQUEST','REASSIGNED','CLINIC_CANCEL',${kinds}));
ALTER TABLE patient_notification DROP CONSTRAINT notification_kind,ADD CONSTRAINT notification_kind CHECK(type IN ('CONFIRMED','REJECTED','RESULT_AVAILABLE','FOLLOWUP_PROPOSED','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED','LEAVE_IMPACT','NEW_OFFER','OFFER_REVOKED','OTHER_REQUEST','REASSIGNED','CLINIC_CANCEL',${kinds}));
CREATE TABLE encounter_revision(booking int REFERENCES appointment,revision int,author int REFERENCES doctor,created timestamptz NOT NULL DEFAULT clock_timestamp(), observations text NOT NULL,conclusion text NOT NULL,instructions text NOT NULL,PRIMARY KEY(booking,revision));
INSERT INTO encounter_revision(booking,revision,author,observations,conclusion,instructions)
SELECT a.id,a.revision,(SELECT "doctorId" FROM appointment_event WHERE "appointmentId"=a.id AND action='DRAFT' ORDER BY id DESC LIMIT 1),observations,conclusion,instructions FROM appointment a JOIN encounter e ON e."appointmentId"=a.id WHERE e."finalizedAt" IS NULL;
CREATE TABLE care_internal(id serial PRIMARY KEY,booking int REFERENCES appointment,actor uuid NOT NULL REFERENCES auth_account,doctor int NOT NULL REFERENCES doctor,action text NOT NULL,reason text NOT NULL,note text,created timestamptz DEFAULT clock_timestamp() NOT NULL);
CREATE TABLE staff_read(account uuid REFERENCES auth_account,notice text,seen timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(account,notice));
CREATE VIEW cancel_source AS SELECT a.id,CASE WHEN e.action='CANCELLED' AND e."actorPatientId"=a."patientId" THEN 'SELF'
WHEN e.action='CLINIC_CANCEL' THEN (SELECT CASE WHEN u.role='ADMIN' THEN 'ADMIN' WHEN u."patientId"=a."patientId" THEN 'CHANGE' END FROM coordination_history h JOIN appointment_reassignment c ON c.id=h.coordination JOIN auth_account u ON h.actor=u.id WHERE c.booking=a.id AND h.action='CLINIC_CANCEL' ORDER BY h.id DESC LIMIT 1) END AS origin FROM appointment a JOIN appointment_event e ON e."appointmentId"=a.id AND e."fromRevision"=a.revision-1 WHERE a."confirmCondition"=-2;
`);
  }
  down(): Promise<void> {
    return Promise.reject(
      Error('Restore independent backup to preserve clinical history'),
    );
  }
}
