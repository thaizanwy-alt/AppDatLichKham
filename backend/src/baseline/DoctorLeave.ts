import { MigrationInterface, QueryRunner } from 'typeorm';
export class DoctorLeave1798243200000 implements MigrationInterface {
  async up(r: QueryRunner) {
    const events =
      "'LEAVE_IMPACT','NEW_OFFER','OFFER_REVOKED','OTHER_REQUEST','REASSIGNED','CLINIC_CANCEL'";
    await r.query(`
CREATE TABLE doctor_leave_request(
 id serial PRIMARY KEY, assignment int NOT NULL REFERENCES "shiftAssignment"(id),
 kind text NOT NULL CHECK(kind IN ('NORMAL','URGENT')), reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500), note text,
 state text NOT NULL DEFAULT 'PENDING' CHECK(state IN ('PENDING','WITHDRAWN','APPROVED','REJECTED')),
 rejection text, created timestamptz NOT NULL DEFAULT clock_timestamp(), decided timestamptz, processor uuid REFERENCES auth_account(id),
 CHECK((state='PENDING')=(decided IS NULL)), CHECK(state!='REJECTED' OR coalesce(length(trim(rejection)),0)>0));
CREATE UNIQUE INDEX one_leave ON doctor_leave_request(assignment) WHERE state IN ('PENDING','APPROVED');
CREATE INDEX leave_queue ON doctor_leave_request(state,kind,created DESC);
CREATE VIEW blocked_assignment AS SELECT assignment FROM doctor_leave_request WHERE state='APPROVED' OR (state='PENDING' AND kind='URGENT');
CREATE TABLE appointment_reassignment(
 id serial PRIMARY KEY, leave_id int NOT NULL REFERENCES doctor_leave_request, booking int NOT NULL REFERENCES appointment,
 original int NOT NULL REFERENCES doctor, previous timestamp NOT NULL, state text NOT NULL CHECK(state IN ('OPEN','SPECIAL','DONE','CANCELLED')),
 updated timestamptz NOT NULL DEFAULT clock_timestamp(), version int NOT NULL DEFAULT 0, UNIQUE(leave_id,booking));
CREATE UNIQUE INDEX one_reassignment ON appointment_reassignment(booking) WHERE state IN ('OPEN','SPECIAL');
CREATE INDEX reassignment_queue ON appointment_reassignment(state,updated DESC);
CREATE TABLE appointment_reassignment_offer(
 id serial PRIMARY KEY, coordination int NOT NULL REFERENCES appointment_reassignment, target int NOT NULL REFERENCES doctor,
 recipient int NOT NULL REFERENCES patient, slot timestamp NOT NULL, created timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires timestamptz NOT NULL, state text NOT NULL DEFAULT 'SENT' CHECK(state IN ('SENT','OTHER','ACCEPTED','REVOKED','CANCELLED')),
 CHECK(created<expires AND expires<=slot AT TIME ZONE 'Asia/Ho_Chi_Minh'),
 EXCLUDE USING gist(coordination WITH =,tstzrange(created,expires,'[)') WITH &&) WHERE(state='SENT'),
 EXCLUDE USING gist(target WITH =,slot WITH =,tstzrange(created,expires,'[)') WITH &&) WHERE(state='SENT'),
 EXCLUDE USING gist(recipient WITH =,slot WITH =,tstzrange(created,expires,'[)') WITH &&) WHERE(state='SENT'));
CREATE INDEX offer_history ON appointment_reassignment_offer(coordination,id DESC);
CREATE VIEW live_hold AS SELECT * FROM appointment_reassignment_offer WHERE state='SENT' AND expires>clock_timestamp();
CREATE TABLE coordination_history(
 id serial PRIMARY KEY, leave_id int NOT NULL REFERENCES doctor_leave_request, coordination int REFERENCES appointment_reassignment,
 actor uuid NOT NULL REFERENCES auth_account(id), action text NOT NULL, prior text, result text NOT NULL, detail text, notify int REFERENCES doctor, created timestamptz NOT NULL DEFAULT clock_timestamp());
CREATE INDEX coordination_inbox ON coordination_history(leave_id,id);
ALTER TABLE appointment_event DROP CONSTRAINT appointment_event_action_check,
 ADD CONSTRAINT appointment_event_action_check CHECK(action IN ('CONFIRMED','REJECTED','DRAFT','RESULT_AVAILABLE','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED','UPDATED',${events}));
ALTER TABLE patient_notification DROP CONSTRAINT notification_kind,
 ADD CONSTRAINT notification_kind CHECK(type IN ('CONFIRMED','REJECTED','RESULT_AVAILABLE','FOLLOWUP_PROPOSED','CHECKED_IN','STARTED','MISSED','CANCELLED','RESCHEDULED',${events}));
`);
  }
  down(): Promise<void> {
    return Promise.reject(
      new Error('Restore an independent backup to preserve leave history'),
    );
  }
}
