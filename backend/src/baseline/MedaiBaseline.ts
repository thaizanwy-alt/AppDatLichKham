import type { MigrationInterface, QueryRunner } from 'typeorm';
export class MedaiBaseline1798070400000 implements MigrationInterface {
  async up(runner: QueryRunner) {
    const [state] = (await runner.query(
      "SELECT current_database() AS db,count(*)::int AS existing FROM pg_tables WHERE schemaname='public' AND tablename<>'medai_schema_history'",
    )) as { db: string; existing: number }[];
    if (state.db !== process.env.DB_NAME || state.existing !== 0)
      throw new Error(
        'Baseline requires an empty explicitly selected database',
      );
    await runner.query(`
SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;
COMMENT ON EXTENSION btree_gist IS 'support for indexing common datatypes in GiST';
CREATE FUNCTION public.ai_assessment_immutable() RETURNS trigger
    LANGUAGE plpgsql
    AS $$ BEGIN IF OLD.status<>'PROCESSING' OR NEW.id<>OLD.id OR NEW."messageId"<>OLD."messageId" OR NEW."patientId"<>OLD."patientId" OR NEW."conversationId"<>OLD."conversationId" OR NEW.input IS DISTINCT FROM OLD.input OR NEW.kind<>OLD.kind OR NEW."createdAt"<>OLD."createdAt" THEN RAISE EXCEPTION 'AI assessment immutable'; END IF; RETURN NEW; END $$;
SET default_tablespace = '';
SET default_table_access_method = heap;
CREATE TABLE public.admin_management_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.admin_management_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.admin_management_migrations_id_seq OWNED BY public.admin_management_migrations.id;
CREATE TABLE public.ai_assessment (
    id integer NOT NULL,
    "messageId" integer NOT NULL,
    "patientId" integer NOT NULL,
    "conversationId" integer NOT NULL,
    kind character varying(5) NOT NULL,
    input jsonb NOT NULL,
    status character varying(12) NOT NULL,
    output jsonb,
    source text,
    "modelVersion" text,
    "errorCode" character varying(64),
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "completedAt" timestamp with time zone,
    CONSTRAINT ai_assessment_check CHECK (((((status)::text = 'SUCCEEDED'::text) AND (output IS NOT NULL) AND (source IS NOT NULL) AND ("modelVersion" IS NOT NULL)) OR (((status)::text <> 'SUCCEEDED'::text) AND (output IS NULL)))),
    CONSTRAINT ai_assessment_kind_check CHECK (((kind)::text = ANY (ARRAY[('TEXT'::character varying)::text, ('IMAGE'::character varying)::text]))),
    CONSTRAINT ai_assessment_status_check CHECK (((status)::text = ANY (ARRAY[('PROCESSING'::character varying)::text, ('SUCCEEDED'::character varying)::text, ('BLOCKED'::character varying)::text, ('FAILED'::character varying)::text])))
);
CREATE SEQUENCE public.ai_assessment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.ai_assessment_id_seq OWNED BY public.ai_assessment.id;
CREATE TABLE public.ai_conversation (
    id integer NOT NULL,
    "patientId" integer NOT NULL,
    title character varying(100) NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "hiddenAt" timestamp with time zone
);
CREATE SEQUENCE public.ai_conversation_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.ai_conversation_id_seq OWNED BY public.ai_conversation.id;
CREATE TABLE public.ai_image (
    id uuid NOT NULL,
    "patientId" integer NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    bytes integer NOT NULL,
    width integer NOT NULL,
    height integer NOT NULL,
    CONSTRAINT ai_image_bytes_check CHECK ((bytes > 0)),
    CONSTRAINT ai_image_height_check CHECK ((height > 0)),
    CONSTRAINT ai_image_width_check CHECK ((width > 0))
);
CREATE TABLE public.ai_message (
    id integer NOT NULL,
    "conversationId" integer NOT NULL,
    "patientId" integer NOT NULL,
    "requestKey" character varying(32) NOT NULL,
    "payloadHash" character varying(64) NOT NULL,
    text text NOT NULL,
    "imageId" uuid,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT ai_message_text_check CHECK (((length(btrim(text)) >= 1) AND (length(btrim(text)) <= 10000)))
);
CREATE SEQUENCE public.ai_message_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.ai_message_id_seq OWNED BY public.ai_message.id;
CREATE TABLE public.ai_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.ai_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.ai_migrations_id_seq OWNED BY public.ai_migrations.id;
CREATE TABLE public.appointment (
    id integer NOT NULL,
    "apTime" timestamp without time zone NOT NULL,
    "confirmDate" timestamp without time zone,
    address character varying(255),
    note text,
    "confirmCondition" integer DEFAULT 0,
    "patientId" integer,
    "doctorName" character varying(255),
    "doctorId" integer,
    "aiDiagnosticPdf" character varying(255),
    "queueNumber" integer,
    "expectedTime" timestamp without time zone,
    "ticketCode" character varying(50),
    "bookingManaged" boolean DEFAULT false NOT NULL,
    "cancelledAt" timestamp with time zone,
    revision integer DEFAULT 0 NOT NULL,
    "followupRecommendationId" integer,
    "parentAppointmentId" integer,
    "followupRequestKey" character varying(32),
    "followupContext" jsonb,
    "aiAssessmentId" integer,
    "patientImageId" uuid,
    CONSTRAINT appointment_ai_patient CHECK ((("aiAssessmentId" IS NULL) OR ("patientId" IS NOT NULL))),
    CONSTRAINT appointment_image_patient CHECK ((("patientImageId" IS NULL) OR ("patientId" IS NOT NULL))),
    CONSTRAINT appointment_revision_check CHECK ((revision >= 0)),
    CONSTRAINT booking_cancel_state CHECK (((("cancelledAt" IS NULL) AND ("confirmCondition" IS DISTINCT FROM '-2'::integer)) OR (("cancelledAt" IS NOT NULL) AND ("confirmCondition" = '-2'::integer)))),
    CONSTRAINT followup_link_check CHECK (((("followupRecommendationId" IS NULL) AND ("parentAppointmentId" IS NULL) AND ("followupRequestKey" IS NULL) AND ("followupContext" IS NULL)) OR (("followupRecommendationId" IS NOT NULL) AND ("parentAppointmentId" IS NOT NULL) AND ("parentAppointmentId" < id) AND (("followupRequestKey")::text ~ '^[a-f0-9]{32}$'::text) AND ("followupRequestKey" IS NOT NULL) AND ("followupContext" IS NOT NULL))))
);
CREATE TABLE public.appointment_event (
    id integer NOT NULL,
    "appointmentId" integer NOT NULL,
    "doctorId" integer NOT NULL,
    "fromRevision" integer NOT NULL,
    action character varying(20) NOT NULL,
    "payloadHash" character varying(64) NOT NULL,
    reason text,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT appointment_event_action_check CHECK (((action)::text = ANY (ARRAY[('CONFIRMED'::character varying)::text, ('REJECTED'::character varying)::text, ('DRAFT'::character varying)::text, ('RESULT_AVAILABLE'::character varying)::text])))
);
CREATE SEQUENCE public.appointment_event_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.appointment_event_id_seq OWNED BY public.appointment_event.id;
CREATE SEQUENCE public.appointment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.appointment_id_seq OWNED BY public.appointment.id;
CREATE TABLE public.auth_account (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    login character varying(100) NOT NULL,
    "passwordHash" character varying(255) NOT NULL,
    role character varying(10) NOT NULL,
    active boolean DEFAULT true NOT NULL,
    "patientId" integer,
    "doctorId" integer,
    CONSTRAINT auth_account_identity CHECK (((((role)::text = 'PATIENT'::text) AND ("patientId" IS NOT NULL) AND ("doctorId" IS NULL)) OR (((role)::text = 'DOCTOR'::text) AND ("doctorId" IS NOT NULL) AND ("patientId" IS NULL)) OR (((role)::text = 'ADMIN'::text) AND ("patientId" IS NULL) AND ("doctorId" IS NULL)))),
    CONSTRAINT auth_account_login_normalized CHECK (((login)::text = lower((login)::text)))
);
CREATE TABLE public.auth_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.auth_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.auth_migrations_id_seq OWNED BY public.auth_migrations.id;
CREATE TABLE public.booking_image_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.booking_image_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.booking_image_migrations_id_seq OWNED BY public.booking_image_migrations.id;
CREATE TABLE public.booking_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.booking_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.booking_migrations_id_seq OWNED BY public.booking_migrations.id;
CREATE TABLE public.clinic_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.clinic_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.clinic_migrations_id_seq OWNED BY public.clinic_migrations.id;
CREATE TABLE public.doctor (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    age integer,
    "dateOfBirth" timestamp without time zone,
    phone character varying(50),
    address character varying(255),
    email character varying(255),
    gender character varying(50),
    specialty character varying(255),
    experience integer DEFAULT 0,
    description text,
    avatar character varying(500),
    "archivedAt" timestamp with time zone
);
CREATE TABLE public.doctor_credential (
    id integer NOT NULL,
    "doctorId" integer NOT NULL,
    kind text NOT NULL,
    title character varying(200) NOT NULL,
    issuer character varying(200),
    "issuedOn" date,
    "isPublic" boolean DEFAULT false NOT NULL,
    "proofType" text,
    proof bytea,
    CONSTRAINT doctor_credential_check CHECK ((("proofType" IS NULL) = (proof IS NULL))),
    CONSTRAINT doctor_credential_kind_check CHECK ((kind = ANY (ARRAY['DEGREE'::text, 'CERTIFICATE'::text]))),
    CONSTRAINT "doctor_credential_proofType_check" CHECK (("proofType" = ANY (ARRAY['application/pdf'::text, 'image/jpeg'::text, 'image/png'::text]))),
    CONSTRAINT doctor_credential_proof_check CHECK (((proof IS NULL) OR ((octet_length(proof) >= 1) AND (octet_length(proof) <= 5242880))))
);
CREATE SEQUENCE public.doctor_credential_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.doctor_credential_id_seq OWNED BY public.doctor_credential.id;
CREATE SEQUENCE public.doctor_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.doctor_id_seq OWNED BY public.doctor.id;
CREATE TABLE public.encounter (
    "appointmentId" integer NOT NULL,
    observations text DEFAULT ''::text NOT NULL,
    conclusion text DEFAULT ''::text NOT NULL,
    instructions text DEFAULT ''::text NOT NULL,
    "aiReportId" uuid,
    "finalizedAt" timestamp with time zone,
    snapshot jsonb,
    CONSTRAINT "encounter_aiReportId_check" CHECK (("aiReportId" IS NULL)),
    CONSTRAINT encounter_check CHECK (((length(observations) <= 10000) AND (length(conclusion) <= 10000) AND (length(instructions) <= 10000))),
    CONSTRAINT encounter_check1 CHECK (((("finalizedAt" IS NULL) AND (snapshot IS NULL)) OR (("finalizedAt" IS NOT NULL) AND (snapshot IS NOT NULL) AND (length(btrim(observations)) > 0) AND (length(btrim(conclusion)) > 0) AND (length(btrim(instructions)) > 0))))
);
CREATE TABLE public.followup_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.followup_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.followup_migrations_id_seq OWNED BY public.followup_migrations.id;
CREATE TABLE public.followup_recommendation (
    id integer NOT NULL,
    "sourceAppointmentId" integer NOT NULL,
    "patientId" integer NOT NULL,
    "doctorId" integer NOT NULL,
    "fromDate" date NOT NULL,
    "toDate" date NOT NULL,
    advice text NOT NULL,
    revision integer DEFAULT 0 NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "updatedAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT followup_recommendation_advice_check CHECK (((length(btrim(advice)) >= 1) AND (length(btrim(advice)) <= 4000))),
    CONSTRAINT followup_recommendation_check CHECK (("fromDate" <= "toDate")),
    CONSTRAINT followup_recommendation_revision_check CHECK ((revision >= 0))
);
CREATE SEQUENCE public.followup_recommendation_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.followup_recommendation_id_seq OWNED BY public.followup_recommendation.id;
CREATE TABLE public.patient (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    gender character varying(50),
    age integer,
    "birthDate" timestamp without time zone,
    email character varying(255),
    phone character varying(50),
    address character varying(255),
    "createdAt" timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    avatar text,
    cccd character varying,
    bhyt character varying,
    password character varying(255),
    "hasBhyt" boolean
);
CREATE SEQUENCE public.patient_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.patient_id_seq OWNED BY public.patient.id;
CREATE TABLE public.patient_notification (
    id integer NOT NULL,
    "patientId" integer NOT NULL,
    "appointmentId" integer NOT NULL,
    "eventId" integer,
    type character varying(20) NOT NULL,
    "createdAt" timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    "readAt" timestamp with time zone,
    "recommendationId" integer,
    "recommendationRevision" integer,
    CONSTRAINT notification_kind CHECK (((type)::text = ANY (ARRAY[('CONFIRMED'::character varying)::text, ('REJECTED'::character varying)::text, ('RESULT_AVAILABLE'::character varying)::text, ('FOLLOWUP_PROPOSED'::character varying)::text]))),
    CONSTRAINT notification_source CHECK (((((type)::text = 'FOLLOWUP_PROPOSED'::text) AND ("eventId" IS NULL) AND ("recommendationId" IS NOT NULL) AND ("recommendationRevision" IS NOT NULL)) OR (((type)::text <> 'FOLLOWUP_PROPOSED'::text) AND ("eventId" IS NOT NULL) AND ("recommendationId" IS NULL) AND ("recommendationRevision" IS NULL))))
);
CREATE SEQUENCE public.patient_notification_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.patient_notification_id_seq OWNED BY public.patient_notification.id;
CREATE TABLE public.profile_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.profile_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.profile_migrations_id_seq OWNED BY public.profile_migrations.id;
CREATE TABLE public.shift (
    id integer NOT NULL,
    type character varying(100) NOT NULL,
    "startTime" timestamp without time zone,
    "endTime" timestamp without time zone
);
CREATE TABLE public."shiftAssignment" (
    id integer NOT NULL,
    type character varying(100),
    "startTime" timestamp without time zone,
    "endTime" timestamp without time zone,
    status character varying(50),
    "doctorId" integer,
    "shiftId" integer,
    duration numeric(4,2),
    "clinicManaged" boolean DEFAULT false NOT NULL
);
CREATE SEQUENCE public."shiftAssignment_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public."shiftAssignment_id_seq" OWNED BY public."shiftAssignment".id;
CREATE SEQUENCE public.shift_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.shift_id_seq OWNED BY public.shift.id;
CREATE TABLE public.visit_migrations (
    id integer NOT NULL,
    "timestamp" bigint NOT NULL,
    name character varying NOT NULL
);
CREATE SEQUENCE public.visit_migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
ALTER SEQUENCE public.visit_migrations_id_seq OWNED BY public.visit_migrations.id;
ALTER TABLE ONLY public.admin_management_migrations ALTER COLUMN id SET DEFAULT nextval('public.admin_management_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.ai_assessment ALTER COLUMN id SET DEFAULT nextval('public.ai_assessment_id_seq'::regclass);
ALTER TABLE ONLY public.ai_conversation ALTER COLUMN id SET DEFAULT nextval('public.ai_conversation_id_seq'::regclass);
ALTER TABLE ONLY public.ai_message ALTER COLUMN id SET DEFAULT nextval('public.ai_message_id_seq'::regclass);
ALTER TABLE ONLY public.ai_migrations ALTER COLUMN id SET DEFAULT nextval('public.ai_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.appointment ALTER COLUMN id SET DEFAULT nextval('public.appointment_id_seq'::regclass);
ALTER TABLE ONLY public.appointment_event ALTER COLUMN id SET DEFAULT nextval('public.appointment_event_id_seq'::regclass);
ALTER TABLE ONLY public.auth_migrations ALTER COLUMN id SET DEFAULT nextval('public.auth_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.booking_image_migrations ALTER COLUMN id SET DEFAULT nextval('public.booking_image_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.booking_migrations ALTER COLUMN id SET DEFAULT nextval('public.booking_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.clinic_migrations ALTER COLUMN id SET DEFAULT nextval('public.clinic_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.doctor ALTER COLUMN id SET DEFAULT nextval('public.doctor_id_seq'::regclass);
ALTER TABLE ONLY public.doctor_credential ALTER COLUMN id SET DEFAULT nextval('public.doctor_credential_id_seq'::regclass);
ALTER TABLE ONLY public.followup_migrations ALTER COLUMN id SET DEFAULT nextval('public.followup_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.followup_recommendation ALTER COLUMN id SET DEFAULT nextval('public.followup_recommendation_id_seq'::regclass);
ALTER TABLE ONLY public.patient ALTER COLUMN id SET DEFAULT nextval('public.patient_id_seq'::regclass);
ALTER TABLE ONLY public.patient_notification ALTER COLUMN id SET DEFAULT nextval('public.patient_notification_id_seq'::regclass);
ALTER TABLE ONLY public.profile_migrations ALTER COLUMN id SET DEFAULT nextval('public.profile_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.shift ALTER COLUMN id SET DEFAULT nextval('public.shift_id_seq'::regclass);
ALTER TABLE ONLY public."shiftAssignment" ALTER COLUMN id SET DEFAULT nextval('public."shiftAssignment_id_seq"'::regclass);
ALTER TABLE ONLY public.visit_migrations ALTER COLUMN id SET DEFAULT nextval('public.visit_migrations_id_seq'::regclass);
ALTER TABLE ONLY public.visit_migrations
    ADD CONSTRAINT "PK_4c8e21eb37dfc0bd0dde630ab69" PRIMARY KEY (id);
ALTER TABLE ONLY public.profile_migrations
    ADD CONSTRAINT "PK_4f08c0210e48669585725fe7f85" PRIMARY KEY (id);
ALTER TABLE ONLY public.auth_migrations
    ADD CONSTRAINT "PK_82f05f50f845bb141e322ebed60" PRIMARY KEY (id);
ALTER TABLE ONLY public.admin_management_migrations
    ADD CONSTRAINT "PK_a6798dcbed62da2574fb5f0e205" PRIMARY KEY (id);
ALTER TABLE ONLY public.followup_migrations
    ADD CONSTRAINT "PK_c50b0cbb00f077bdc8b0360ca98" PRIMARY KEY (id);
ALTER TABLE ONLY public.booking_migrations
    ADD CONSTRAINT "PK_c5382c074fd8ec7a0ce503dfc70" PRIMARY KEY (id);
ALTER TABLE ONLY public.ai_migrations
    ADD CONSTRAINT "PK_d22ba8a469f682d189500783b5a" PRIMARY KEY (id);
ALTER TABLE ONLY public.booking_image_migrations
    ADD CONSTRAINT "PK_f26528f1615ce5be8ed6f43fe02" PRIMARY KEY (id);
ALTER TABLE ONLY public.clinic_migrations
    ADD CONSTRAINT "PK_f5d97d796068cf766b6b5c4b092" PRIMARY KEY (id);
ALTER TABLE ONLY public.ai_assessment
    ADD CONSTRAINT "ai_assessment_id_patientId_key" UNIQUE (id, "patientId");
ALTER TABLE ONLY public.ai_assessment
    ADD CONSTRAINT "ai_assessment_messageId_key" UNIQUE ("messageId");
ALTER TABLE ONLY public.ai_assessment
    ADD CONSTRAINT ai_assessment_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.ai_conversation
    ADD CONSTRAINT "ai_conversation_id_patientId_key" UNIQUE (id, "patientId");
ALTER TABLE ONLY public.ai_conversation
    ADD CONSTRAINT ai_conversation_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.ai_image
    ADD CONSTRAINT "ai_image_id_patientId_key" UNIQUE (id, "patientId");
ALTER TABLE ONLY public.ai_image
    ADD CONSTRAINT ai_image_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.ai_message
    ADD CONSTRAINT "ai_message_conversationId_requestKey_key" UNIQUE ("conversationId", "requestKey");
ALTER TABLE ONLY public.ai_message
    ADD CONSTRAINT "ai_message_id_patientId_key" UNIQUE (id, "patientId");
ALTER TABLE ONLY public.ai_message
    ADD CONSTRAINT ai_message_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.appointment_event
    ADD CONSTRAINT "appointment_event_appointmentId_fromRevision_key" UNIQUE ("appointmentId", "fromRevision");
ALTER TABLE ONLY public.appointment_event
    ADD CONSTRAINT appointment_event_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT appointment_patient_pair UNIQUE (id, "patientId");
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT appointment_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT "auth_account_doctorId_key" UNIQUE ("doctorId");
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT auth_account_login_key UNIQUE (login);
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT "auth_account_patientId_key" UNIQUE ("patientId");
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT auth_account_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT booking_doctor_no_overlap EXCLUDE USING gist ("doctorId" WITH =, tsrange("apTime", ("apTime" + '00:15:00'::interval), '[)'::text) WITH &&) WHERE (("confirmCondition" = ANY (ARRAY[0, 1, 4])));
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT booking_patient_no_overlap EXCLUDE USING gist ("patientId" WITH =, tsrange("apTime", ("apTime" + '00:15:00'::interval), '[)'::text) WITH &&) WHERE (("confirmCondition" = ANY (ARRAY[0, 1, 4])));
ALTER TABLE ONLY public.doctor_credential
    ADD CONSTRAINT doctor_credential_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.doctor
    ADD CONSTRAINT doctor_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.encounter
    ADD CONSTRAINT encounter_pkey PRIMARY KEY ("appointmentId");
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT followup_notification_once UNIQUE ("recommendationId", "recommendationRevision");
ALTER TABLE ONLY public.followup_recommendation
    ADD CONSTRAINT "followup_recommendation_id_sourceAppointmentId_patientId_key" UNIQUE (id, "sourceAppointmentId", "patientId");
ALTER TABLE ONLY public.followup_recommendation
    ADD CONSTRAINT followup_recommendation_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.followup_recommendation
    ADD CONSTRAINT "followup_recommendation_sourceAppointmentId_key" UNIQUE ("sourceAppointmentId");
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT followup_retry_key UNIQUE ("followupRecommendationId", "followupRequestKey");
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT "patient_notification_eventId_key" UNIQUE ("eventId");
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT patient_notification_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.patient
    ADD CONSTRAINT patient_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public."shiftAssignment"
    ADD CONSTRAINT "shiftAssignment_pkey" PRIMARY KEY (id);
ALTER TABLE ONLY public.shift
    ADD CONSTRAINT shift_pkey PRIMARY KEY (id);
CREATE INDEX ai_conversation_patient ON public.ai_conversation USING btree ("patientId", id DESC);
CREATE UNIQUE INDEX auth_account_single_admin ON public.auth_account USING btree (role) WHERE ((role)::text = 'ADMIN'::text);
CREATE INDEX clinic_roster_day ON public."shiftAssignment" USING btree ("startTime", "doctorId") WHERE ("clinicManaged" AND ((status)::text = 'ACTIVE'::text));
CREATE INDEX doctor_credential_doctor ON public.doctor_credential USING btree ("doctorId", id);
CREATE UNIQUE INDEX followup_one_active ON public.appointment USING btree ("followupRecommendationId") WHERE (("followupRecommendationId" IS NOT NULL) AND ("confirmCondition" = ANY (ARRAY[0, 1, 4])));
CREATE INDEX notification_patient_idx ON public.patient_notification USING btree ("patientId", id DESC);
CREATE TRIGGER ai_assessment_immutable BEFORE UPDATE ON public.ai_assessment FOR EACH ROW EXECUTE FUNCTION public.ai_assessment_immutable();
ALTER TABLE ONLY public.ai_assessment
    ADD CONSTRAINT "ai_assessment_conversationId_patientId_fkey" FOREIGN KEY ("conversationId", "patientId") REFERENCES public.ai_conversation(id, "patientId");
ALTER TABLE ONLY public.ai_assessment
    ADD CONSTRAINT "ai_assessment_messageId_patientId_fkey" FOREIGN KEY ("messageId", "patientId") REFERENCES public.ai_message(id, "patientId");
ALTER TABLE ONLY public.ai_conversation
    ADD CONSTRAINT "ai_conversation_patientId_fkey" FOREIGN KEY ("patientId") REFERENCES public.patient(id);
ALTER TABLE ONLY public.ai_image
    ADD CONSTRAINT "ai_image_patientId_fkey" FOREIGN KEY ("patientId") REFERENCES public.patient(id);
ALTER TABLE ONLY public.ai_message
    ADD CONSTRAINT "ai_message_conversationId_patientId_fkey" FOREIGN KEY ("conversationId", "patientId") REFERENCES public.ai_conversation(id, "patientId");
ALTER TABLE ONLY public.ai_message
    ADD CONSTRAINT "ai_message_imageId_patientId_fkey" FOREIGN KEY ("imageId", "patientId") REFERENCES public.ai_image(id, "patientId");
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT appointment_ai_owner FOREIGN KEY ("aiAssessmentId", "patientId") REFERENCES public.ai_assessment(id, "patientId");
ALTER TABLE ONLY public.appointment_event
    ADD CONSTRAINT "appointment_event_appointmentId_fkey" FOREIGN KEY ("appointmentId") REFERENCES public.appointment(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.appointment_event
    ADD CONSTRAINT "appointment_event_doctorId_fkey" FOREIGN KEY ("doctorId") REFERENCES public.doctor(id);
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT appointment_image_owner FOREIGN KEY ("patientImageId", "patientId") REFERENCES public.ai_image(id, "patientId") ON DELETE RESTRICT;
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT "auth_account_doctorId_fkey" FOREIGN KEY ("doctorId") REFERENCES public.doctor(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.auth_account
    ADD CONSTRAINT "auth_account_patientId_fkey" FOREIGN KEY ("patientId") REFERENCES public.patient(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.doctor_credential
    ADD CONSTRAINT "doctor_credential_doctorId_fkey" FOREIGN KEY ("doctorId") REFERENCES public.doctor(id) ON DELETE RESTRICT;
ALTER TABLE ONLY public.encounter
    ADD CONSTRAINT "encounter_appointmentId_fkey" FOREIGN KEY ("appointmentId") REFERENCES public.appointment(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT fk_appointment_doctor FOREIGN KEY ("doctorId") REFERENCES public.doctor(id) ON DELETE SET NULL;
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT fk_appointment_patient FOREIGN KEY ("patientId") REFERENCES public.patient(id) ON DELETE CASCADE;
ALTER TABLE ONLY public."shiftAssignment"
    ADD CONSTRAINT fk_shift_assignment_doctor FOREIGN KEY ("doctorId") REFERENCES public.doctor(id) ON DELETE CASCADE;
ALTER TABLE ONLY public."shiftAssignment"
    ADD CONSTRAINT fk_shift_assignment_shift FOREIGN KEY ("shiftId") REFERENCES public.shift(id) ON DELETE SET NULL;
ALTER TABLE ONLY public.appointment
    ADD CONSTRAINT followup_link_fk FOREIGN KEY ("followupRecommendationId", "parentAppointmentId", "patientId") REFERENCES public.followup_recommendation(id, "sourceAppointmentId", "patientId") ON DELETE CASCADE;
ALTER TABLE ONLY public.followup_recommendation
    ADD CONSTRAINT "followup_recommendation_doctorId_fkey" FOREIGN KEY ("doctorId") REFERENCES public.doctor(id);
ALTER TABLE ONLY public.followup_recommendation
    ADD CONSTRAINT "followup_recommendation_sourceAppointmentId_patientId_fkey" FOREIGN KEY ("sourceAppointmentId", "patientId") REFERENCES public.appointment(id, "patientId") ON DELETE CASCADE;
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT "patient_notification_appointmentId_fkey" FOREIGN KEY ("appointmentId") REFERENCES public.appointment(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT "patient_notification_eventId_fkey" FOREIGN KEY ("eventId") REFERENCES public.appointment_event(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT "patient_notification_patientId_fkey" FOREIGN KEY ("patientId") REFERENCES public.patient(id);
ALTER TABLE ONLY public.patient_notification
    ADD CONSTRAINT "patient_notification_recommendationId_fkey" FOREIGN KEY ("recommendationId") REFERENCES public.followup_recommendation(id) ON DELETE CASCADE;

SET search_path TO public;`);
  }
  down(): Promise<void> {
    return Promise.reject(
      new Error(
        'Restore a verified backup instead of dropping application tables',
      ),
    );
  }
}
