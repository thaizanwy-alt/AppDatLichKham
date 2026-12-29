import { MigrationInterface, QueryRunner } from 'typeorm';
export class ResultVersion1798416000000 implements MigrationInterface {
  async up(q: QueryRunner) {
    await q.query(`
ALTER TABLE appointment_event ADD COLUMN "resultVersion" int;
DO $$ DECLARE r record; old_expr text; BEGIN
 FOR r IN SELECT * FROM (VALUES ('appointment_event','appointment_event_action_check','action'),('patient_notification','notification_kind','type')) AS c(tbl,ck,col)
 LOOP
 SELECT pg_get_expr(conbin,conrelid) INTO STRICT old_expr FROM pg_constraint WHERE conrelid=r.tbl::regclass AND conname=r.ck;
 EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I, ADD CONSTRAINT %I CHECK ((%s) OR %I=''RESULT_CORRECTED'')',r.tbl,r.ck,r.ck,old_expr,r.col);
 END LOOP;
END $$;
CREATE TABLE visit_result_version(
 booking int REFERENCES encounter("appointmentId"), version int CHECK(version>=1),
 previous int, author int REFERENCES doctor(id), actor uuid REFERENCES auth_account(id),
 issued timestamptz NOT NULL, revision int NOT NULL, legacy boolean NOT NULL DEFAULT false,
 observations text, conclusion text, instructions text, reason text, explanation text,
 snapshot jsonb, photo bytea, PRIMARY KEY(booking,version), UNIQUE(booking,revision),
 FOREIGN KEY(booking,previous) REFERENCES visit_result_version(booking,version),
 CHECK((version=1 AND previous IS NULL) OR (version>1 AND previous IS NOT NULL AND previous=version-1 AND length(trim(coalesce(reason,'')))>0)),
 CHECK((legacy AND version=1) OR (author IS NOT NULL AND actor IS NOT NULL AND observations IS NOT NULL AND conclusion IS NOT NULL AND instructions IS NOT NULL)),
 CHECK(version=1 OR (snapshot IS NULL AND photo IS NULL))
);
CREATE TABLE visit_result_document(booking int, version int, status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','failed','ready')), payload bytea, sha256 text,PRIMARY KEY(booking,version),FOREIGN KEY(booking,version) REFERENCES visit_result_version(booking,version),
CHECK((status='ready' AND payload IS NOT NULL AND sha256 IS NOT NULL AND sha256=encode(sha256(payload),'hex')) OR (status<>'ready' AND payload IS NULL AND sha256 IS NULL)));
INSERT INTO visit_result_version(booking,version,author,issued,revision,legacy,observations,conclusion,instructions,snapshot)
SELECT e."appointmentId",1,(SELECT ev."doctorId" FROM appointment_event ev WHERE ev."appointmentId"=a.id AND action='RESULT_AVAILABLE' ORDER BY id DESC LIMIT 1),e."finalizedAt",a.revision,true,e.observations,e.conclusion,e.instructions,e.snapshot FROM encounter e JOIN appointment a ON a.id=e."appointmentId" WHERE e."finalizedAt" IS NOT NULL AND a."confirmCondition"=2;
INSERT INTO visit_result_document(booking,version) SELECT booking,version FROM visit_result_version;
CREATE VIEW current_visit_result AS SELECT DISTINCT ON(booking) booking,version,issued,author,observations,conclusion,instructions FROM visit_result_version ORDER BY booking,version DESC;
CREATE FUNCTION guard_result_history() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
IF TG_TABLE_NAME='visit_result_document' THEN IF OLD.status<>'ready' AND TG_OP='UPDATE' AND NEW.booking=OLD.booking AND NEW.version=OLD.version THEN RETURN NEW; END IF; END IF;
RAISE EXCEPTION 'Published record is immutable'; END $$;
CREATE TRIGGER immutable_version BEFORE UPDATE OR DELETE ON visit_result_version FOR EACH ROW EXECUTE FUNCTION guard_result_history();
CREATE TRIGGER immutable_pdf BEFORE UPDATE OR DELETE ON visit_result_document FOR EACH ROW EXECUTE FUNCTION guard_result_history();
CREATE TRIGGER immutable_final BEFORE UPDATE OR DELETE ON encounter FOR EACH ROW WHEN (OLD."finalizedAt" IS NOT NULL) EXECUTE FUNCTION guard_result_history();
`);
  }
  down(): Promise<void> {
    return Promise.reject(
      new Error(
        'Restore a verified independent backup instead of dropping issued results',
      ),
    );
  }
}
