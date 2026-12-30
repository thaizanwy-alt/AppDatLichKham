import sharp from 'sharp';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { storageDirectory } from '../database/storage.config';
import {
  BadRequestException,
  ConflictException,
  ServiceUnavailableException,
} from '@nestjs/common';
import { snapshot as saveVersion } from '../handover/care.service';
import { serial } from '../leave/common';
import { Action, clinicClock, transition } from './workflow';
import {
  Injectable,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import { DataSource, EntityManager } from 'typeorm';
import { createHash } from 'node:crypto';
import { Principal } from '../auth/access';
import { BookingService } from '../booking/booking.service';
import {
  CancelVisitDto,
  CorrectionDto,
  EncounterDto,
  RejectVisitDto,
  VisitActionDto,
  NotificationQueryDto,
} from './visit.dto';
import { encounterContent, VisitError } from './visit.rules';
import { confirmedSymptoms } from '../ai/ai.service';
import { attachedSkin } from '../ai/skin-preview';

type BookedVisit = import('../booking/booking.service').BookedVisit;
type Identity = {
  name: string;
  gender: string | null;
  birthDate: string | null;
};
type Profile = {
  cccd: string | null;
  phone: string | null;
  email: string | null;
  address: string | null;
  bhyt: string | null;
  hasBhyt: boolean | null;
};
type Specialty = { specialty: string | null };
type Advice = { fromDate: string; toDate: string; advice: string };
type Published = {
  version: number;
  author: number | null;
  issued: Date;
  observations: string | null;
  conclusion: string | null;
  instructions: string | null;
  explanation: string | null;
};
type Clinical = Pick<Published, 'observations' | 'conclusion' | 'instructions'>;
export function changed(a: Clinical, b: Clinical) {
  return (
    a.observations !== b.observations ||
    a.conclusion !== b.conclusion ||
    a.instructions !== b.instructions
  );
}
type Snapshot = {
  managed?: boolean;
  address?: string | null;
  image?: string | null;
  skinResult?: NonNullable<Awaited<ReturnType<typeof attachedSkin>>>['output'];
  summary?: ReturnType<typeof confirmedSymptoms>;
  intake?: ReturnType<typeof summaryIntake>;
  mode?: string;
  followup?: Advice;
  checkedInAt?: Date | string | null;
  startedAt?: Date | string | null;
  intakeDoctor?: string;
  patient?: Identity;
  pdfProfile?: Profile;
  pdfSpecialty?: string | null;
  aiAssessmentId?: number | null;
  doctorName?: string | null;
  apTime?: Date | string;
  note?: string | null;
  clinic?: { name: string; address: string | null; phone: string | null };
};
type Encounter = {
  observations: string | null;
  conclusion: string | null;
  instructions: string | null;
  finalizedAt: Date | null;
  snapshot: Snapshot | null;
};
type Report = {
  id: number;
  kind: string;
  source: string | null;
  modelVersion: string | null;
  input: unknown;
  output: { mode?: string } | null;
  status: string;
  createdAt: Date;
  completedAt: Date | null;
};
type Notice = {
  id: number;
  appointmentId: number;
  type: string;
  createdAt: Date;
  readAt: Date | null;
  recommendationId: number | null;
  recommendationRevision: number | null;
  reason: string | null;
  cancelSource: string | null;
};
const pdfProfileSql = `SELECT cccd,phone,email,address,bhyt,"hasBhyt"
 FROM patient WHERE id=$1`;

function summaryIntake(report: Report | null) {
  if (
    !report ||
    report.source !== 'server-symptom-summary' ||
    !confirmedSymptoms(report)
  )
    return undefined;
  const original = confirmedSymptoms({
    ...report,
    source: 'patient-confirmed',
  });
  if (!original) return undefined;
  return {
    original,
    model: report.modelVersion,
    generatedAt: report.completedAt,
    resultId: report.id,
    outputEdited: false,
    confirmed: true,
  };
}

function summaryMode(attachment: Report | null): string {
  const mode = attachment?.output?.mode;
  if (mode === 'MOCK' || mode === 'GEMINI' || mode === 'GROQ') return mode;
  return attachment?.source === 'server-symptom-summary' &&
    attachment?.modelVersion === 'intake-v2'
    ? 'MOCK'
    : '';
}

export function publicationTime(now: Date, previous?: Date | null): Date {
  if (!Number.isFinite(now.getTime()) || (previous && now < previous)) {
    throw new ConflictException(
      'Thời gian máy chủ chưa hợp lệ. Vui lòng thử lại sau.',
    );
  }
  return now;
}

@Injectable()
export class VisitService {
  constructor(
    private readonly db: DataSource,
    private readonly bookings: BookingService,
  ) {}
  // Kiểm chủ lịch hoặc bác sĩ phụ trách hiện tại mỗi lần mở, kể cả từ thông báo cũ.
  private authorize(row: BookedVisit, user: Principal) {
    if (
      !(
        (user.role === 'PATIENT' && row.patientId === user.patientId) ||
        (user.role === 'DOCTOR' && row.doctorId === user.doctorId)
      )
    )
      throw new NotFoundException('Resource not found');
  }
  private async attachment(m: EntityManager, row: BookedVisit) {
    if (!row.aiAssessmentId) return null;
    const [report] = await m.query<Report[]>(
      `SELECT id,kind,input,status,output,source,"modelVersion","createdAt","completedAt"
   FROM ai_assessment WHERE id=$1 AND "patientId"=$2 AND status='SUCCEEDED'`,
      [row.aiAssessmentId, row.patientId],
    );
    return report ?? null;
  }
  // Dựng dữ liệu theo vai trò để bản nháp không lọt vào kết quả của bệnh nhân.
  private async project(m: EntityManager, row: BookedVisit, user: Principal) {
    this.authorize(row, user);
    const [patient] = await m.query<Identity & { id: number }[]>(
      `SELECT id,name,gender,to_char("birthDate",'YYYY-MM-DD') AS "birthDate" FROM patient WHERE id=$1`,
      [row.patientId],
    );
    const [encounter] = await m.query<Encounter[]>(
      `SELECT coalesce(v.observations,e.observations) observations,coalesce(v.conclusion,e.conclusion) conclusion,coalesce(v.instructions,e.instructions) instructions,e."finalizedAt",e.snapshot,v.version,v.issued,v.author,v.explanation FROM encounter e LEFT JOIN visit_result_version v ON v.booking=e."appointmentId" AND v.version=(SELECT max(version) FROM visit_result_version WHERE booking=$1) WHERE e."appointmentId"=$1`,
      [row.id],
    );
    const events = await m.query<
      { id: number; action: string; reason: string | null; createdAt: Date }[]
    >(
      `SELECT id,action,reason,"createdAt" FROM appointment_event WHERE "appointmentId"=$1 AND ($2 OR action<>'DRAFT') ORDER BY id`,
      [row.id, user.role === 'DOCTOR'],
    );
    const recommendations = await m.query<
      Advice &
        {
          id: number;
          sourceAppointmentId: number;
          doctorId: number;
          revision: number;
        }[]
    >(
      `SELECT id,"sourceAppointmentId","doctorId",to_char("fromDate",'YYYY-MM-DD') AS "fromDate",to_char("toDate",'YYYY-MM-DD') AS "toDate",advice,revision FROM followup_recommendation WHERE "sourceAppointmentId"=$1`,
      [row.id],
    );
    const followupAppointments = await m.query<
      {
        id: number;
        followupRecommendationId: number;
        doctorId: number;
        doctorName: string | null;
        confirmCondition: number | null;
        apTime: string;
      }[]
    >(
      `SELECT id,"followupRecommendationId","doctorId","doctorName","confirmCondition",to_char("apTime",'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS "apTime" FROM appointment WHERE "parentAppointmentId"=$1 ORDER BY id`,
      [row.id],
    );
    const attachment = await this.attachment(m, row);
    const frozen = encounter?.snapshot;
    const symptomSummary = frozen?.summary ?? confirmedSymptoms(attachment);
    if (encounter?.snapshot) {
      const { pdfProfile, pdfSpecialty, ...publicSnapshot } =
        encounter.snapshot;
      void pdfProfile;
      void pdfSpecialty;
      encounter.snapshot = publicSnapshot;
    }
    return {
      otherActive:
        user.role === 'DOCTOR' && row.checkedInAt && !row.startedAt
          ? (
              await m.query<unknown[]>(
                'SELECT 1 FROM appointment WHERE "doctorId"=$1 AND id<>$2 AND "startedAt" IS NOT NULL AND care IS NULL AND "confirmCondition" IN (1,4) LIMIT 1',
                [user.doctorId, row.id],
              )
            ).length > 0
          : false,
      appointment: row,
      patient,
      encounter:
        encounter && (user.role === 'DOCTOR' || encounter.finalizedAt)
          ? encounter
          : null,
      events,
      skinResult: frozen?.skinResult ?? (await attachedSkin(m, row))?.output,
      symptomSummary,
      symptomSummaryMode: symptomSummary
        ? (frozen?.mode ?? summaryMode(attachment))
        : undefined,
      symptomIntake: frozen?.intake ?? summaryIntake(attachment),
      aiReport: symptomSummary ? null : attachment,
      recommendations,
      followupAppointments,
    };
  }
  // Đọc chi tiết trong giao dịch để kiểm quyền và dựng nội dung từ cùng lượt.
  async read(id: number, user: Principal) {
    return this.db.transaction(async (m) =>
      this.project(m, await this.bookings.record(id, m, true), user),
    );
  }
  // Liệt kê phiên bản của một lượt đã kiểm quyền, tách riêng lịch sử đính chính.
  async versions(id: number, user: Principal) {
    return this.db.transaction(async (m) => {
      const a = await this.bookings.record(id, m, true);
      this.authorize(a, user);
      if (a.confirmCondition !== 2) throw new NotFoundException();
      return m.query<Published[]>(
        `SELECT v.version,v.previous,v.author,v.issued,v.explanation,v.legacy,v.observations,v.conclusion,v.instructions,d.status,d.sha256,first.snapshot->>'doctorName' AS "authorName",v.revision FROM visit_result_version v JOIN visit_result_version first ON first.booking=v.booking AND first.version=1 JOIN visit_result_document d ON d.booking=v.booking AND d.version=v.version WHERE v.booking=$1 ORDER BY v.version DESC`,
        [id],
      );
    });
  }
  // Phát hành phiên bản tiếp theo cùng lý do, giữ nguyên phiên bản đã phát hành.
  async correct(id: number, u: Principal, b: CorrectionDto) {
    if (u.role !== 'DOCTOR' || !u.doctorId) throw new ForbiddenException();
    const fields = encounterContent(b, true),
      reason = b.reason.trim(),
      explanation = b.explanation?.trim() || null;
    if (!reason) throw new BadRequestException('Cần lý do đính chính.');
    const hash = createHash('sha256')
      .update(
        JSON.stringify({ fields, reason, explanation, version: b.version }),
      )
      .digest('hex');
    return this.db.transaction(async (m) => {
      const a = await this.bookings.record(id, m, true);
      this.authorize(a, u);
      if (a.confirmCondition !== 2) throw new ConflictException();
      const [current] = await m.query<Published[]>(
        'SELECT * FROM current_visit_result WHERE booking=$1',
        [id],
      );
      if (!current) throw new ConflictException();
      if (
        current.author !== u.doctorId ||
        !(
          await m.query<unknown[]>(
            'SELECT 1 FROM auth_account WHERE id=$1 AND active AND "doctorId"=$2 FOR SHARE',
            [u.id, u.doctorId],
          )
        ).length
      )
        throw new ForbiddenException();
      if (current.version !== b.version || a.revision !== b.expectedRevision) {
        const [retry] = await m.query<{ id: number }[]>(
          `SELECT id FROM appointment_event WHERE "appointmentId"=$1 AND "fromRevision"=$2 AND actor=$3 AND action='RESULT_CORRECTED' AND "payloadHash"=$4 AND "resultVersion"=$5`,
          [id, b.expectedRevision, u.id, hash, current.version],
        );
        if (retry) return { version: current.version };
        throw new ConflictException(
          'Đã có thay đổi. Tải lại kết quả trước khi đính chính.',
        );
      }
      if (!changed(current, fields))
        throw new BadRequestException('Nội dung chưa thay đổi.');
      const n = current.version + 1,
        issued = publicationTime(clinicClock.now(), current.issued);
      await m.query(
        `INSERT INTO visit_result_version(booking,version,previous,author,actor,issued,revision,observations,conclusion,instructions,reason,explanation) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [
          id,
          n,
          b.version,
          u.doctorId,
          u.id,
          issued,
          a.revision + 1,
          fields.observations,
          fields.conclusion,
          fields.instructions,
          reason,
          explanation,
        ],
      );
      await m.query(
        'INSERT INTO visit_result_document(booking,version) VALUES($1,$2)',
        [id, n],
      );
      await m.query('UPDATE appointment SET revision=revision+1 WHERE id=$1', [
        id,
      ]);
      const [event] = await m.query<{ id: number }[]>(
        `INSERT INTO appointment_event("appointmentId","doctorId",actor,"fromRevision",action,"payloadHash","createdAt","resultVersion") VALUES($1,$2,$3,$4,'RESULT_CORRECTED',$5,$6,$7) RETURNING id`,
        [id, u.doctorId, u.id, a.revision, hash, issued, n],
      );
      await m.query(
        `INSERT INTO patient_notification("patientId","appointmentId","eventId",type) VALUES($1,$2,$3,'RESULT_CORRECTED')`,
        [a.patientId, id, event.id],
      );
      return { version: n };
    });
  }
  // Ghép nội dung đúng phiên bản với ảnh và thông tin đã chốt tại V1.
  async readPdf(id: number, user: Principal, version?: number) {
    return this.db.transaction(async (m) => {
      const a = await this.bookings.record(id, m);
      this.authorize(a, user);
      if (a.confirmCondition !== 2) throw new NotFoundException();
      const [r] = await m.query<
        (Published & {
          snapshot: Snapshot | null;
          photo: Buffer | null;
          finalizedAt: Date;
          historical: boolean;
        })[]
      >(
        `SELECT v.observations,v.conclusion,v.instructions,v.issued,v.version,v.explanation,f.snapshot,f.photo,f.legacy AS historical,f.issued AS "finalizedAt" FROM visit_result_version v JOIN visit_result_version f ON f.booking=v.booking AND f.version=1 WHERE v.booking=$1 AND ($2::int IS NULL OR v.version=$2) ORDER BY v.version DESC LIMIT 1`,
        [id, version],
      );
      if (!r) throw new NotFoundException();
      const s = r.snapshot ?? {};
      return {
        appointment: {
          id,
          patientId: a.patientId,
          bookingManaged: s.managed,
          address: s.address,
          patientImageId: s.image,
          apTime: s.apTime,
          doctorName: s.doctorName,
          note: s.note,
        },
        encounter: r,
        profile: s.pdfProfile,
        specialty: s.pdfSpecialty,
        usesCurrentProfile: false,
        symptomSummary: s.summary,
        skinResult: s.skinResult,
        symptomIntake: s.intake,
        summaryMode: s.mode ?? '',
        followup: s.followup,
      };
    });
  }
  // Khóa theo lượt và phiên bản để hai yêu cầu đồng thời dùng chung bản PDF đã tạo.
  async document(id: number, version: number, render: () => Promise<Buffer>) {
    const bytes = await this.db.transaction(async (m) => {
      const [d] = await m.query<
        { payload: Buffer | null; sha256: string; status: string }[]
      >(
        'SELECT payload,sha256,status FROM visit_result_document WHERE booking=$1 AND version=$2 FOR UPDATE',
        [id, version],
      );
      if (!d) throw new NotFoundException();
      if (d.status === 'ready') {
        if (
          !d.payload ||
          createHash('sha256').update(d.payload).digest('hex') !== d.sha256
        )
          throw new ServiceUnavailableException(
            'Không xác minh được tài liệu.',
          );
        return d.payload;
      }
      let pdf: Buffer;
      try {
        pdf = await render();
      } catch {
        await m.query(
          "UPDATE visit_result_document SET status='failed' WHERE booking=$1 AND version=$2",
          [id, version],
        );
        return null;
      }
      await m.query(
        "UPDATE visit_result_document SET status='ready',payload=$3,sha256=$4 WHERE booking=$1 AND version=$2",
        [id, version, pdf, createHash('sha256').update(pdf).digest('hex')],
      );
      return pdf;
    });
    if (!bytes)
      throw new ServiceUnavailableException(
        'Chưa tạo được PDF. Vui lòng thử lại.',
      );
    return bytes;
  }
  // Duyệt, tiếp nhận và ghi khám đều kiểm lại người phụ trách và revision trước khi ghi.
  async action(
    id: number,
    user: Principal,
    action: Action,
    dto: VisitActionDto | RejectVisitDto | CancelVisitDto | EncounterDto,
  ) {
    if (user.role !== 'DOCTOR') throw new ForbiddenException();
    const reason =
      action === 'REJECTED' || action === 'CLINIC_CANCEL'
        ? (dto as RejectVisitDto | CancelVisitDto).reason.trim()
        : null;
    if (action === 'REJECTED' && (!reason || reason.length > 2000))
      throw new VisitError('REJECTION_REASON_REQUIRED', 400);
    if (action === 'CLINIC_CANCEL' && (!reason || reason.length > 2000))
      throw new VisitError('CANCEL_REASON_REQUIRED', 400);
    const content =
      action === 'DRAFT' || action === 'RESULT_AVAILABLE'
        ? encounterContent(dto as EncounterDto, action === 'RESULT_AVAILABLE')
        : null;
    const hash = createHash('sha256')
      .update(JSON.stringify({ action, reason, content }))
      .digest('hex');
    return this.db.transaction(async (m) => {
      await m.query(serial);
      const row = await this.bookings.record(id, m, true);
      this.authorize(row, user);
      if (row.coordination || row.care)
        throw new VisitError('INVALID_VISIT_STATE');
      const [replay] = await m.query<
        { action: string; doctorId: number; payloadHash: string }[]
      >(
        'SELECT action,"doctorId","payloadHash" FROM appointment_event WHERE "appointmentId"=$1 AND "fromRevision"=$2',
        [id, dto.expectedRevision],
      );
      if (
        replay?.action === action &&
        replay.doctorId === user.doctorId &&
        replay.payloadHash === hash
      )
        return this.project(m, row, user);
      if (row.revision !== dto.expectedRevision)
        throw new VisitError('STALE_APPOINTMENT');
      const [existing] = await m.query<{ finalizedAt: Date | null }[]>(
        'SELECT "finalizedAt" FROM encounter WHERE "appointmentId"=$1',
        [id],
      );
      if (existing?.finalizedAt) throw new VisitError('ENCOUNTER_LOCKED');
      const now = clinicClock.now();
      if (action === 'RESULT_AVAILABLE') publicationTime(now, row.startedAt);
      if (
        action === 'STARTED' &&
        (
          await m.query<unknown[]>(
            `SELECT 1 FROM appointment WHERE id<>$1 AND "doctorId"=$2 AND "startedAt" IS NOT NULL AND care IS NULL AND "confirmCondition" IN(1,4) LIMIT 1`,
            [id, row.doctorId],
          )
        ).length
      )
        throw new VisitError('VISIT_NOT_READY');
      const state = transition(
        { ...row, hasEncounter: !!existing },
        action,
        now,
      );
      if (content) {
        let snapshotValue: Snapshot | null = null;
        if (action === 'RESULT_AVAILABLE') {
          const [patient] = await m.query<Identity[]>(
            `SELECT name,gender,to_char("birthDate",'YYYY-MM-DD') AS "birthDate" FROM patient WHERE id=$1 FOR SHARE`,
            [row.patientId],
          );
          const [pdfProfile] = await m.query<Profile[]>(
            pdfProfileSql + ' FOR SHARE',
            [row.patientId],
          );
          const [doctor] = await m.query<(Specialty & { name: string })[]>(
            'SELECT name,specialty FROM doctor WHERE id=$1 FOR SHARE',
            [row.doctorId],
          );
          const attachment = await this.attachment(m, row);
          const [intake] = await m.query<{ name: string }[]>(
            'SELECT d.name FROM appointment_event ev JOIN doctor d ON d.id=ev."doctorId" WHERE ev."appointmentId"=$1 AND ev.action=\'CHECKED_IN\' ORDER BY ev.id LIMIT 1',
            [id],
          );
          snapshotValue = {
            managed: row.bookingManaged,
            address: row.address,
            image: row.patientImageId,
            skinResult: (await attachedSkin(m, row))?.output,
            summary: confirmedSymptoms(attachment),
            intake: summaryIntake(attachment),
            mode: summaryMode(attachment),
            checkedInAt: row.checkedInAt,
            startedAt: row.startedAt,
            intakeDoctor: intake?.name,
            patient,
            pdfProfile,
            pdfSpecialty: doctor?.specialty ?? null,
            aiAssessmentId: confirmedSymptoms(attachment)
              ? null
              : (row.aiAssessmentId ?? null),
            doctorName: doctor?.name ?? row.doctorName,
            apTime: row.apTime,
            note: row.note,
            clinic: {
              name:
                process.env.CLINIC_NAME ||
                'Phòng khám Smart Healthcare (DEMO local)',
              address: process.env.CLINIC_ADDRESS || null,
              phone: process.env.CLINIC_PHONE || null,
            },
          };
        }
        await m.query(
          `INSERT INTO encounter ("appointmentId",observations,conclusion,instructions,"finalizedAt",snapshot)
      VALUES($1,$2,$3,$4,CASE WHEN $5 THEN $7::timestamptz ELSE NULL END,$6::jsonb)
      ON CONFLICT ("appointmentId") DO UPDATE SET observations=EXCLUDED.observations,conclusion=EXCLUDED.conclusion,instructions=EXCLUDED.instructions,"finalizedAt"=EXCLUDED."finalizedAt",snapshot=EXCLUDED.snapshot`,
          [
            id,
            content.observations,
            content.conclusion,
            content.instructions,
            action === 'RESULT_AVAILABLE',
            snapshotValue ? JSON.stringify(snapshotValue) : null,
            now,
          ],
        );
        await saveVersion(m, id, row.revision + 1, row.doctorId);
      }
      await m.query(
        `UPDATE appointment SET "confirmCondition"=$2,revision=revision+1,
    "checkedInAt"=CASE WHEN $4='CHECKED_IN' THEN $5 ELSE "checkedInAt" END,"startedAt"=CASE WHEN $4='STARTED' THEN $5 ELSE "startedAt" END,"missedAt"=CASE WHEN $4='MISSED' THEN $5 ELSE "missedAt" END,"cancelledAt"=CASE WHEN $4='CLINIC_CANCEL' THEN $5 ELSE "cancelledAt" END,"confirmDate"=CASE WHEN $3 THEN (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Ho_Chi_Minh') ELSE "confirmDate" END WHERE id=$1`,
        [id, state, action === 'CONFIRMED', action, now],
      );
      const [event] = await m.query<{ id: number }[]>(
        `INSERT INTO appointment_event ("appointmentId","doctorId",actor,"fromRevision",action,"payloadHash",reason,"createdAt") VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id`,
        [
          id,
          user.doctorId,
          action === 'CLINIC_CANCEL' ? user.id : null,
          dto.expectedRevision,
          action,
          hash,
          reason,
          now,
        ],
      );
      if (action === 'RESULT_AVAILABLE') {
        let photo: Buffer | null = null;
        const key = row.patientImageId;
        if (
          key &&
          /^[a-f0-9-]{36}$/i.test(key) &&
          (
            await m.query<unknown[]>(
              'SELECT 1 FROM ai_image WHERE id=$1 AND "patientId"=$2',
              [key, row.patientId],
            )
          ).length
        ) {
          try {
            const bytes = await readFile(
              join(
                storageDirectory(
                  String(m.connection.options.database),
                  'ai-images',
                ),
                key + '.jpg',
              ),
            );
            if ((await sharp(bytes).metadata()).format === 'jpeg') {
              await sharp(bytes).stats();
              photo = bytes;
            }
          } catch {
            photo = null;
          }
        }
        await m.query(
          'INSERT INTO visit_result_version(booking,version,author,actor,issued,revision,observations,conclusion,instructions,snapshot,photo) SELECT "appointmentId",1,$2,$3,"finalizedAt",$4,observations,conclusion,instructions,snapshot,$5 FROM encounter WHERE "appointmentId"=$1',
          [id, user.doctorId, user.id, row.revision + 1, photo],
        );
        await m.query(
          'INSERT INTO visit_result_document(booking,version) VALUES($1,1)',
          [id],
        );
        await m.query(
          'UPDATE appointment_event SET "resultVersion"=1,actor=$2 WHERE id=$1',
          [event.id, user.id],
        );
      }
      if (action !== 'DRAFT')
        await m.query(
          `INSERT INTO patient_notification ("patientId","appointmentId","eventId",type) VALUES($1,$2,$3,$4)`,
          [row.patientId, id, event.id, action],
        );
      return this.project(m, await this.bookings.record(id, m), user);
    });
  }
  // Lọc theo người nhận và trạng thái đọc trước khi trả danh sách.
  async notifications(user: Principal, query: NotificationQueryDto = {}) {
    if (user.role !== 'PATIENT') throw new ForbiddenException();
    return this.db.query<Notice[]>(
      `SELECT n.id,e."resultVersion",n."appointmentId",n.type,n."createdAt",n."readAt",n."recommendationId",n."recommendationRevision",
   CASE WHEN n.type='REASSIGNED' AND e."afterSlot" ? 'doctorId' THEN (e."afterSlot"->>'doctorId')::int ELSE COALESCE(e."doctorId",r."doctorId",a."doctorId") END AS "doctorId",COALESCE(d.name,a."doctorName") AS "doctorName",
   CASE WHEN n.type IN ('REJECTED','CLINIC_CANCEL') THEN e.reason ELSE NULL END AS reason,
   CASE WHEN n.type='CLINIC_CANCEL' AND e.actor IS NOT NULL THEN 'DOCTOR' ELSE NULL END AS "cancelSource"
   FROM patient_notification n JOIN appointment a ON a.id=n."appointmentId" AND a."patientId"=n."patientId"
   LEFT JOIN appointment_event e ON e.id=n."eventId" AND e."appointmentId"=n."appointmentId"
   LEFT JOIN followup_recommendation r ON r.id=n."recommendationId" AND r."patientId"=n."patientId" AND r."sourceAppointmentId"=n."appointmentId"
   LEFT JOIN doctor d ON d.id=CASE WHEN n.type='REASSIGNED' AND e."afterSlot" ? 'doctorId' THEN (e."afterSlot"->>'doctorId')::int ELSE COALESCE(e."doctorId",r."doctorId",a."doctorId") END
   WHERE n."patientId"=$1 AND ($2::int IS NULL OR n.id<$2) AND (NOT $3::boolean OR n."readAt" IS NULL)
   ORDER BY n.id DESC LIMIT $4`,
      [
        user.patientId,
        query.beforeId ?? null,
        query.unread === 'true',
        query.limit ?? 100,
      ],
    );
  }
  // Chuông bệnh nhân đếm thông báo chưa đọc độc lập với lịch chờ duyệt của bác sĩ.
  async notificationCount(user: Principal) {
    if (user.role !== 'PATIENT') throw new ForbiddenException();
    return (
      await this.db.query<{ count: number }[]>(
        `SELECT count(*)::int AS count FROM patient_notification n
   JOIN appointment a ON a.id=n."appointmentId" AND a."patientId"=n."patientId"
   WHERE n."patientId"=$1 AND n."readAt" IS NULL`,
        [user.patientId],
      )
    )[0];
  }
  // Đánh dấu trong phạm vi tài khoản hiện tại, không ảnh hưởng hộp thư khác.
  async readAllNotifications(user: Principal) {
    if (user.role !== 'PATIENT') throw new ForbiddenException();
    return (
      await this.db.query<{ updatedCount: number }[]>(
        `WITH updated AS (UPDATE patient_notification SET "readAt"=CURRENT_TIMESTAMP
   WHERE "patientId"=$1 AND "readAt" IS NULL RETURNING id) SELECT count(*)::int AS "updatedCount" FROM updated`,
        [user.patientId],
      )
    )[0];
  }
  // Kiểm người nhận trước khi đánh dấu một thông báo theo mã.
  async readNotification(id: number, user: Principal) {
    if (user.role !== 'PATIENT') throw new ForbiddenException();
    // TypeORM's pg UPDATE raw result is [rows, affectedCount], unlike SELECT.
    // Project through a SELECT so an unmatched owner returns [] and a real row
    // is one object, rather than treating an empty nested array as success.
    const [row] = await this.db.query<{ id: number; readAt: Date }[]>(
      `WITH updated AS (
    UPDATE patient_notification SET "readAt"=COALESCE("readAt",CURRENT_TIMESTAMP)
    WHERE id=$1 AND "patientId"=$2 RETURNING id,"appointmentId",type,"readAt"
  ) SELECT * FROM updated`,
      [id, user.patientId],
    );
    if (!row) throw new NotFoundException('Resource not found');
    return row;
  }
  // Chỉ mở kết quả nguồn thông qua liên kết tái khám đã kiểm quyền.
  async priorResult(id: number, user: Principal) {
    return this.db.transaction(async (m) => {
      const child = await this.bookings.record(id, m, true);
      this.authorize(child, user);
      if (!child.parentAppointmentId) throw new NotFoundException();
      const [source] = await m.query<
        {
          id: number;
          doctorName: string | null;
          observations: string;
          conclusion: string;
          instructions: string;
          finalizedAt: Date;
        }[]
      >(
        `SELECT a.id,a."doctorName",v.observations,v.conclusion,v.instructions,v.version,e."finalizedAt" FROM appointment a JOIN encounter e ON e."appointmentId"=a.id JOIN current_visit_result v ON v.booking=a.id JOIN followup_recommendation r ON r.id=$3 AND r."sourceAppointmentId"=a.id AND r."patientId"=$2 WHERE a.id=$1 AND a."patientId"=$2 AND a."confirmCondition"=2 AND e."finalizedAt" IS NOT NULL`,
        [
          child.parentAppointmentId,
          child.patientId,
          child.followupRecommendationId,
        ],
      );
      if (!source) throw new NotFoundException();
      return source;
    });
  }
  // Đếm lịch còn chờ của bác sĩ thay vì dùng độ dài danh sách đang lọc.
  async pendingCount(user: Principal) {
    if (user.role !== 'DOCTOR') throw new ForbiddenException();
    return (
      await this.db.query<{ count: number }[]>(
        'SELECT count(*)::int AS count FROM appointment WHERE "doctorId"=$1 AND "confirmCondition"=0',
        [user.doctorId],
      )
    )[0];
  }
}
