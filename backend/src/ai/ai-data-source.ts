import { MigrationInterface, QueryRunner, DataSource } from 'typeorm';
import { createClinicDataSource } from '../doctor/clinic-data-source';
export class AiWorkspace1792886406000 implements MigrationInterface {
  name = 'AiWorkspace1792886406000';
  async up(q: QueryRunner) {
    const rowsdb: unknown = await q.query('SELECT current_database() AS name');
    const db: unknown = Array.isArray(rowsdb) ? rowsdb[0] : undefined;
    if (
      !db ||
      typeof db !== 'object' ||
      !('name' in db) ||
      typeof db.name !== 'string'
    )
      throw new Error('Unexpected migration query result');
    if (
      !/^smart_healthcare_auth_test_\d{8}_\d{6}$/.test(db.name) ||
      db.name !== process.env.DB_NAME
    )
      throw Error('AI migration requires explicit approved test database');
    if (
      !(await q.hasTable('followup_recommendation')) ||
      (await q.hasTable('ai_conversation')) ||
      (await q.hasColumn('appointment', 'aiAssessmentId'))
    )
      throw Error('AI workspace precondition failed');
    await q.query(
      `CREATE TABLE ai_conversation(id serial PRIMARY KEY,"patientId" integer NOT NULL REFERENCES patient(id),title varchar(100) NOT NULL,"createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,"hiddenAt" timestamptz NULL,UNIQUE(id,"patientId"))`,
    );
    await q.query(
      `CREATE TABLE ai_image(id uuid PRIMARY KEY,"patientId" integer NOT NULL REFERENCES patient(id),"createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,bytes integer NOT NULL CHECK(bytes>0),width integer NOT NULL CHECK(width>0),height integer NOT NULL CHECK(height>0),UNIQUE(id,"patientId"))`,
    );
    await q.query(`CREATE TABLE ai_message(id serial PRIMARY KEY,"conversationId" integer NOT NULL,"patientId" integer NOT NULL,"requestKey" varchar(32) NOT NULL,"payloadHash" varchar(64) NOT NULL,text text NOT NULL CHECK(length(btrim(text)) BETWEEN 1 AND 10000),"imageId" uuid NULL,"createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
   UNIQUE("conversationId","requestKey"),UNIQUE(id,"patientId"),FOREIGN KEY("conversationId","patientId") REFERENCES ai_conversation(id,"patientId"),FOREIGN KEY("imageId","patientId") REFERENCES ai_image(id,"patientId"))`);
    await q.query(`CREATE TABLE ai_assessment(id serial PRIMARY KEY,"messageId" integer NOT NULL UNIQUE,"patientId" integer NOT NULL,"conversationId" integer NOT NULL,kind varchar(5) NOT NULL CHECK(kind IN ('TEXT','IMAGE')),input jsonb NOT NULL,status varchar(12) NOT NULL CHECK(status IN ('PROCESSING','SUCCEEDED','BLOCKED','FAILED')),output jsonb NULL,source text NULL,"modelVersion" text NULL,"errorCode" varchar(64) NULL,"createdAt" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,"completedAt" timestamptz NULL,
   UNIQUE(id,"patientId"),FOREIGN KEY("messageId","patientId") REFERENCES ai_message(id,"patientId"),FOREIGN KEY("conversationId","patientId") REFERENCES ai_conversation(id,"patientId"),CHECK((status='SUCCEEDED' AND output IS NOT NULL AND source IS NOT NULL AND "modelVersion" IS NOT NULL) OR (status<>'SUCCEEDED' AND output IS NULL)))`);
    await q.query(
      `CREATE FUNCTION ai_assessment_immutable() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF OLD.status<>'PROCESSING' OR NEW.id<>OLD.id OR NEW."messageId"<>OLD."messageId" OR NEW."patientId"<>OLD."patientId" OR NEW."conversationId"<>OLD."conversationId" OR NEW.input IS DISTINCT FROM OLD.input OR NEW.kind<>OLD.kind OR NEW."createdAt"<>OLD."createdAt" THEN RAISE EXCEPTION 'AI assessment immutable'; END IF; RETURN NEW; END $$`,
    );
    await q.query(
      'CREATE TRIGGER ai_assessment_immutable BEFORE UPDATE ON ai_assessment FOR EACH ROW EXECUTE FUNCTION ai_assessment_immutable()',
    );
    await q.query(
      'CREATE INDEX ai_conversation_patient ON ai_conversation("patientId",id DESC)',
    );
    await q.query(
      'ALTER TABLE appointment ADD "aiAssessmentId" integer NULL,ADD CONSTRAINT appointment_ai_owner FOREIGN KEY("aiAssessmentId","patientId") REFERENCES ai_assessment(id,"patientId"),ADD CONSTRAINT appointment_ai_patient CHECK("aiAssessmentId" IS NULL OR "patientId" IS NOT NULL)',
    );
  }
  async down(q: QueryRunner) {
    const rowsdb: unknown = await q.query('SELECT current_database() AS name');
    const db: unknown = Array.isArray(rowsdb) ? rowsdb[0] : undefined;
    if (
      !db ||
      typeof db !== 'object' ||
      !('name' in db) ||
      typeof db.name !== 'string'
    )
      throw new Error('Unexpected migration query result');
    if (
      !/^smart_healthcare_auth_test_\d{8}_\d{6}$/.test(db.name) ||
      db.name !== process.env.DB_NAME
    )
      throw Error('AI rollback requires explicit test database');
    const rowsused: unknown = await q.query(
      'SELECT EXISTS(SELECT 1 FROM ai_conversation) OR EXISTS(SELECT 1 FROM ai_image) OR EXISTS(SELECT 1 FROM appointment WHERE "aiAssessmentId" IS NOT NULL) AS used',
    );
    const used: unknown = Array.isArray(rowsused) ? rowsused[0] : undefined;
    if (
      !used ||
      typeof used !== 'object' ||
      !('used' in used) ||
      typeof used.used !== 'boolean'
    )
      throw new Error('Unexpected migration query result');
    if (used.used) throw Error('AI data exists; rollback refused');
    await q.query(
      'ALTER TABLE appointment DROP CONSTRAINT appointment_ai_owner,DROP CONSTRAINT appointment_ai_patient,DROP COLUMN "aiAssessmentId"',
    );
    await q.query(
      'DROP TABLE ai_assessment,ai_message,ai_image,ai_conversation',
    );
    await q.query('DROP FUNCTION ai_assessment_immutable()');
  }
}
export const createAiDataSource = () =>
  new DataSource({
    ...createClinicDataSource().options,
    migrations: [AiWorkspace1792886406000],
    migrationsTableName: 'ai_migrations',
  });
