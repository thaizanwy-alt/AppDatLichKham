import { serial } from '../leave/common';
import { createHash } from 'node:crypto';
import { permissions, phaseSql } from '../visits/workflow';
import { AiError } from '../ai/ai-inference';
import { attachSkin, attachedSkin } from '../ai/skin-preview';
import { checkChatShare } from '../ai/skin-chat';
import { assertAiAttachment, requireSummaryResult } from '../ai/ai.service';
import { Injectable, NotFoundException, GoneException } from '@nestjs/common';
import { VisitError } from '../visits/visit.rules';
import { DataSource, EntityManager } from 'typeorm';
import { BookingDto, ChangeBookingDto } from './booking.dto';
import {
  BookingError,
  bookingTime,
  bookingDay,
  bookingSlots,
  SLOT_MINUTES,
} from './booking.rules';
import { assertBookingProfile } from '../patient/profile.rules';
import {
  CLINIC,
  clinicBooking,
  clinicDays,
  openDay,
} from '../doctor/clinic-policy';

type IdRow = { id: number };
type PublicDoctor = IdRow & {
  name: string;
  specialty: string | null;
  experience: number | null;
  description: string | null;
  avatar: string | null;
};
type SlotDoctor = Pick<PublicDoctor, 'id' | 'name' | 'specialty'> & {
  active: boolean;
};
type SlotRow = SlotDoctor & {
  time: string;
  scheduled: boolean;
  occupied: boolean;
};
type Recommendation = {
  id: number;
  sourceAppointmentId: number;
  patientId: number;
  fromDate: string;
  toDate: string;
  advice: string;
  revision: number;
};
type BookingRow = Omit<
  import('../patient/entities/appointment.entity').AppointmentEntity,
  'doctor' | 'patient'
> & {
  checkedInAt: Date | null;
  startedAt: Date | null;
  shiftEnd: Date | null;
  care: string | null;
  target: number | null;
  coordination?: number | null;
  hasEncounter: boolean;
  workflowStatus: number;
  wallTime: string;
  patientImageId: string | null;
  hasSymptomSummary: boolean;
};
export type BookedVisit = Omit<
  BookingRow,
  'wallTime' | 'followupRequestKey' | 'hasEncounter'
>;
@Injectable()
export class BookingService {
  constructor(private readonly db: DataSource) {}
  // Chặn ghi lịch nếu hồ sơ thực trong giao dịch vẫn chưa đủ thông tin.
  private async requireProfile(patientId: number, manager: EntityManager) {
    const [patient] = await manager.query<Record<string, unknown>[]>(
      `SELECT name,gender,phone,address,cccd,bhyt,"hasBhyt",to_char("birthDate",'YYYY-MM-DD') AS "birthDate" FROM patient WHERE id=$1 FOR SHARE`,
      [patientId],
    );
    if (!patient) throw new NotFoundException('Resource not found');
    assertBookingProfile(patient);
  }
  private readonly projection = `SELECT a.*,COALESCE((SELECT origin FROM cancel_source WHERE id=a.id),(SELECT 'DOCTOR' FROM appointment_event e WHERE a."confirmCondition"=-2 AND e."appointmentId"=a.id AND e."fromRevision"=a.revision-1 AND e.action='CLINIC_CANCEL' AND e.actor IS NOT NULL LIMIT 1)) AS "cancelSource",(SELECT id FROM appointment_reassignment WHERE booking=a.id AND state='OPEN') AS coordination, ${phaseSql} AS "workflowStatus",
    EXISTS(SELECT 1 FROM encounter WHERE "appointmentId"=a.id) AS "hasEncounter",
    (SELECT max(least(sa."endTime",s."endTime")) AT TIME ZONE 'Asia/Ho_Chi_Minh' FROM "shiftAssignment" sa JOIN shift s ON s.id=sa."shiftId"
      WHERE sa."doctorId"=a."doctorId" AND sa.status='ACTIVE' AND sa."clinicManaged" AND NOT EXISTS(SELECT 1 FROM blocked_assignment b WHERE b.assignment=sa.id)
      AND greatest(sa."startTime",s."startTime")<=a."apTime" AND least(sa."endTime",s."endTime")>=a."apTime"+interval '15 minutes') AS "shiftEnd", EXISTS(SELECT 1 FROM ai_assessment ai
    WHERE ai.id=a."aiAssessmentId" AND ai."patientId"=a."patientId"
      AND ai.source IN ('patient-confirmed','server-symptom-summary') AND ai.status='SUCCEEDED'
      AND ai.input->>'purpose'='PATIENT_CONFIRMED_SYMPTOMS') AS "hasSymptomSummary",
    to_char(a."apTime", 'YYYY-MM-DD"T"HH24:MI:SS') AS "wallTime" FROM appointment a`;
  private map(row: BookingRow) {
    const { wallTime, followupRequestKey, ...result } = row;
    void followupRequestKey;
    result.apTime = new Date(`${wallTime}+07:00`);
    if (result.bookingManaged)
      result.aiDiagnosticPdf = `/appointments/${result.id}/pdf`;
    const { hasEncounter, ...safe } = result;
    void hasEncounter;
    return { ...safe, permissions: permissions(result) };
  }
  // Đọc một lịch và chỉ khóa hàng khi luồng gọi cần cập nhật trạng thái.
  async record(id: number, manager = this.db.manager, lock = false) {
    const [row] = await manager.query<BookingRow[]>(
      `${this.projection} WHERE a.id=$1${lock ? ' FOR UPDATE OF a' : ''}`,
      [id],
    );
    if (!row) throw new NotFoundException('Resource not found');
    return this.map(row);
  }
  // Giới hạn danh sách theo bệnh nhân đã đăng nhập trước khi ứng dụng lọc.
  async list(patientId: number) {
    return (
      await this.db.query<BookingRow[]>(
        `${this.projection} WHERE a."patientId"=$1 ORDER BY a."apTime" DESC, a.id DESC`,
        [patientId],
      )
    ).map((row) => this.map(row));
  }
  // Dùng bác sĩ đang phụ trách để cập nhật phạm vi danh sách sau chuyển giao.
  async doctorList(doctorId: number) {
    // Explicit minimum Patient projection; no password/contact/CCCD/BHYT relations.
    const rows = await this.db.query<BookingRow[]>(
      `${this.projection.replace(
        'a.*,',
        `a.*,
      json_build_object('id',p.id,'name',p.name,'age',p.age,'gender',p.gender,'birthDate',p."birthDate") AS patient,
      CASE WHEN a."confirmCondition"=2 AND e."finalizedAt" IS NOT NULL THEN 'FINALIZED'
           WHEN a."confirmCondition" IN (1,4) AND e."appointmentId" IS NOT NULL
                AND e."finalizedAt" IS NULL THEN 'DRAFT'
           ELSE 'BOOKING' END AS "encounterState",`,
      )}
      LEFT JOIN patient p ON p.id=a."patientId"
      LEFT JOIN encounter e ON e."appointmentId"=a.id
      WHERE a."doctorId"=$1 ORDER BY a."apTime"`,
      [doctorId],
    );
    return rows.map((row) => this.map(row));
  }
  // Đối chiếu chủ lịch trước khi cho người bệnh thao tác trên mã nhận từ URL.
  private async owner(
    id: number,
    patientId: number,
    manager: EntityManager,
    lock = true,
  ) {
    const row = await this.record(id, manager, lock);
    if (row.patientId !== patientId)
      throw new NotFoundException('Resource not found');
    return row;
  }
  // Toàn bộ lượt khám phải nằm trong ca bác sĩ, kể cả phút kết thúc.
  async shift(
    manager: EntityManager,
    doctorId: number,
    time: ReturnType<typeof bookingTime>,
  ) {
    clinicBooking(time.wall);
    await manager.query('SELECT pg_advisory_xact_lock(17928865,$1::int)', [
      +time.wall.slice(0, 10).replaceAll('-', ''),
    ]);
    const [doctor] = await manager.query<{ id: number; name: string }[]>(
      'SELECT id,name FROM doctor WHERE id=$1 AND "archivedAt" IS NULL FOR SHARE',
      [doctorId],
    );
    if (!doctor) throw new BookingError('DOCTOR_NOT_FOUND', 404);
    if (
      !(
        await manager.query<unknown[]>(
          `SELECT 1 FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' AND active FOR SHARE`,
          [doctorId],
        )
      ).length
    )
      throw new BookingError('OUTSIDE_SCHEDULE');
    const assignments = await manager.query<IdRow[]>(
      `SELECT sa.id FROM "shiftAssignment" sa JOIN shift s ON s.id=sa."shiftId"
      WHERE sa."doctorId"=$1 AND sa.status='ACTIVE' AND sa."clinicManaged" AND NOT EXISTS(SELECT 1 FROM blocked_assignment b WHERE b.assignment=sa.id)
      AND sa."startTime" <= $2::timestamp AND sa."endTime" >= $3::timestamp
      AND s."startTime" <= $2::timestamp AND s."endTime" >= $3::timestamp FOR SHARE OF sa,s`,
      [doctorId, time.wall, time.endWall],
    );
    if (!assignments.length) throw new BookingError('OUTSIDE_SCHEDULE');
    return doctor;
  }
  // Xét giao khoảng của cả hai bên, cho phép khung kế tiếp bắt đầu ngay lúc khung cũ kết thúc.
  async conflict(
    manager: EntityManager,
    patientId: number,
    doctorId: number,
    time: ReturnType<typeof bookingTime>,
    exclude?: number,
    ownOffer?: number,
  ) {
    const rows = await manager.query<IdRow[]>(
      `SELECT id FROM appointment WHERE "confirmCondition" IN (0,1,4) AND care IS DISTINCT FROM 'CLOSED'
      AND ("patientId"=$1 OR "doctorId"=$2) AND "apTime" < $4::timestamp
      AND "apTime" + interval '15 minutes' > $3::timestamp AND ($5::int IS NULL OR id<>$5) UNION ALL SELECT id FROM live_hold WHERE (recipient=$1 OR target=$2) AND slot=$3::timestamp AND id IS DISTINCT FROM $6::int LIMIT 1`,
      [
        patientId,
        doctorId,
        time.wall,
        time.endWall,
        exclude ?? null,
        ownOffer ?? null,
      ],
    );
    if (rows.length) throw new BookingError('APPOINTMENT_CONFLICT');
  }
  private translate(error: unknown): never {
    if (!error || typeof error !== 'object') throw error;
    const nested =
      'driverError' in error &&
      error.driverError &&
      typeof error.driverError === 'object'
        ? error.driverError
        : {};
    const code =
      'code' in error ? error.code : 'code' in nested ? nested.code : undefined;
    const constraint =
      'constraint' in error
        ? error.constraint
        : 'constraint' in nested
          ? nested.constraint
          : undefined;
    if (
      code === '23P01' &&
      typeof constraint === 'string' &&
      ['booking_doctor_no_overlap', 'booking_patient_no_overlap'].includes(
        constraint,
      )
    )
      throw new BookingError('APPOINTMENT_CONFLICT');
    if (error instanceof Error) throw error;
    throw new Error('Booking transaction failed', { cause: error });
  }
  // Đặt chỗ và gắn các tham chiếu đã xác nhận trong cùng giao dịch để tránh lịch thiếu tệp.
  async create(patientId: number, dto: BookingDto, session?: string) {
    try {
      return await this.db.transaction(async (manager) => {
        await manager.query(serial);
        const summaryId = dto.symptomSummaryResultId;
        const sourceVersion = dto.symptomSummarySourceVersion;
        if (
          (summaryId === undefined) !== (sourceVersion === undefined) ||
          (dto.aiAssessmentId !== undefined && summaryId !== undefined)
        ) {
          throw new AiError('AI_ATTACHMENT_CONFLICT');
        }
        if (summaryId !== undefined && sourceVersion !== undefined) {
          await requireSummaryResult(
            manager,
            patientId,
            summaryId,
            sourceVersion,
          );
        }
        if (dto.aiAssessmentId !== undefined)
          await assertAiAttachment(manager, dto.aiAssessmentId, patientId);
        const patientImageId = dto.patientImageId?.toLowerCase();
        if (
          dto.skinPreviewRef &&
          (!patientImageId || dto.aiAssessmentId !== undefined)
        )
          throw new AiError('AI_ATTACHMENT_CONFLICT');
        if (
          patientImageId &&
          !(
            await manager.query<unknown[]>(
              'SELECT 1 FROM ai_image WHERE id=$1 AND "patientId"=$2 FOR KEY SHARE',
              [patientImageId, patientId],
            )
          ).length
        )
          throw new NotFoundException('Resource not found');
        const consent = checkChatShare(patientId, session, dto);
        const link = await this.followup(patientId, dto, manager);
        if (link?.existing) return this.record(link.existing, manager);
        // The assessment row is locked until commit. Preserve follow-up idempotency above.
        if (
          summaryId !== undefined &&
          (
            await manager.query<IdRow[]>(
              'SELECT id FROM appointment WHERE "aiAssessmentId"=$1 LIMIT 1',
              [summaryId],
            )
          ).length
        )
          throw new AiError('AI_SUMMARY_STALE', 409);
        await this.requireProfile(patientId, manager);
        const time = bookingTime(dto.apTime);
        const doctor = await this.shift(manager, dto.doctorId, time);
        await this.conflict(manager, patientId, dto.doctorId, time);
        const assessmentId = summaryId ?? dto.aiAssessmentId ?? null;
        const [row] = await manager.query<IdRow[]>(
          `INSERT INTO appointment ("patientId","doctorId","doctorName","apTime",address,note,"confirmCondition","bookingManaged","followupRecommendationId","parentAppointmentId","followupRequestKey","followupContext","aiAssessmentId"${patientImageId ? ',"patientImageId"' : ''})
          VALUES ($1,$2,$3,$4::timestamp,$5,$6,0,true,$7,$8,$9,$10::jsonb,$11${patientImageId ? ',$12' : ''}) RETURNING id`,
          [
            patientId,
            dto.doctorId,
            doctor.name,
            time.wall,
            dto.address ?? null,
            dto.note ?? null,
            link?.id ?? null,
            link?.parent ?? null,
            link ? dto.followupRequestKey : null,
            link ? JSON.stringify(link.snapshot) : null,
            assessmentId,
            ...(patientImageId ? [patientImageId] : []),
          ],
        );
        if (!row) throw new Error('Appointment insert returned no ID');
        if (dto.skinPreviewRef)
          await attachSkin(
            manager,
            row.id,
            patientId,
            patientImageId,
            dto.skinPreviewRef,
            session,
            consent,
          );
        return this.record(row.id, manager);
      });
    } catch (error) {
      this.translate(error);
    }
  }
  // Ghi dấu thay đổi do bệnh nhân thực hiện cùng lần cập nhật lịch.
  private async patientEvent(
    m: EntityManager,
    before: BookedVisit,
    action: 'CANCELLED' | 'RESCHEDULED' | 'UPDATED',
  ) {
    const after = await this.record(before.id, m);
    const slot = (v: BookedVisit) =>
      JSON.stringify({
        doctorId: v.doctorId,
        apTime: v.apTime,
        status: v.confirmCondition,
      });
    const hash = createHash('sha256')
      .update(action + slot(before) + slot(after))
      .digest('hex');
    const [event] = await m.query<{ id: number }[]>(
      `INSERT INTO appointment_event ("appointmentId","doctorId","actorPatientId","fromRevision",action,"payloadHash","beforeSlot","afterSlot") VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id`,
      [
        before.id,
        before.doctorId,
        before.patientId,
        before.revision,
        action,
        hash,
        slot(before),
        slot(after),
      ],
    );
    if (action !== 'UPDATED')
      await m.query(
        `INSERT INTO patient_notification ("patientId","appointmentId","eventId",type) VALUES($1,$2,$3,$4)`,
        [before.patientId, before.id, event.id, action],
      );
    return after;
  }
  // Khóa lịch cũ, kiểm phiên bản và kiểm giờ thay thế trước khi trả chỗ.
  async update(id: number, patientId: number, dto: ChangeBookingDto) {
    try {
      return await this.db.transaction(async (manager) => {
        await manager.query(serial);
        const previous = await this.owner(id, patientId, manager);
        if (
          dto.aiAssessmentId !== undefined ||
          dto.symptomSummaryResultId !== undefined ||
          dto.symptomSummarySourceVersion !== undefined
        )
          throw new AiError('AI_LINK_IMMUTABLE', 400);
        if (
          dto.patientImageId !== undefined ||
          dto.skinPreviewRef !== undefined ||
          dto.skinChatId !== undefined ||
          dto.skinChatRevision !== undefined
        )
          throw new BookingError('BOOKING_IMAGE_IMMUTABLE', 400);
        if (
          dto.followupRecommendationId !== undefined ||
          dto.followupRequestKey !== undefined
        )
          throw new VisitError('FOLLOWUP_LINK_IMMUTABLE', 400);
        if (previous.followupRecommendationId)
          await this.activeDoctor(dto.doctorId, manager);
        if (
          dto.expectedRevision !== undefined &&
          dto.expectedRevision !== previous.revision
        )
          throw new VisitError('STALE_APPOINTMENT');
        if (!previous.permissions.canReschedule)
          throw new BookingError('APPOINTMENT_NOT_EDITABLE');
        if (
          (
            await manager.query<unknown[]>(
              'SELECT 1 FROM encounter WHERE "appointmentId"=$1',
              [id],
            )
          ).length
        )
          throw new VisitError('ENCOUNTER_LOCKED');
        await this.requireProfile(patientId, manager);
        const time = bookingTime(dto.apTime);
        const doctor = await this.shift(manager, dto.doctorId, time);
        await this.conflict(manager, patientId, dto.doctorId, time, id);
        const moved =
          previous.doctorId !== dto.doctorId ||
          previous.apTime.getTime() !== time.instant.getTime();
        await manager.query(
          `UPDATE appointment SET revision=revision+1,"doctorId"=$2,"doctorName"=$3,"apTime"=$4::timestamp,
          address=$5,note=$6,"bookingManaged"=true,"confirmCondition"=CASE WHEN $7 THEN 0 ELSE "confirmCondition" END,
          "confirmDate"=CASE WHEN $7 THEN NULL ELSE "confirmDate" END,
          "queueNumber"=CASE WHEN $7 THEN NULL ELSE "queueNumber" END,
          "expectedTime"=CASE WHEN $7 THEN NULL ELSE "expectedTime" END,
          "ticketCode"=CASE WHEN $7 THEN NULL ELSE "ticketCode" END WHERE id=$1`,
          [
            id,
            dto.doctorId,
            doctor.name,
            time.wall,
            dto.address ?? previous.address,
            dto.note === undefined ? previous.note : dto.note,
            moved,
          ],
        );
        return this.patientEvent(
          manager,
          previous,
          moved ? 'RESCHEDULED' : 'UPDATED',
        );
      });
    } catch (error) {
      this.translate(error);
    }
  }
  // Áp dụng quyền hủy ở thời điểm ghi kể cả khi nút trên thiết bị vẫn đang bật.
  async cancel(id: number, patientId: number, expectedRevision?: number) {
    return this.db.transaction(async (manager) => {
      await manager.query(serial);
      const previous = await this.owner(id, patientId, manager);
      if (
        expectedRevision !== undefined &&
        expectedRevision !== previous.revision
      )
        throw new VisitError('STALE_APPOINTMENT');
      if (!previous.permissions.canCancel)
        throw new BookingError('APPOINTMENT_NOT_EDITABLE');
      await manager.query(
        `UPDATE appointment SET revision=revision+1,"confirmCondition"=-2,"cancelledAt"=CURRENT_TIMESTAMP,"bookingManaged"=true WHERE id=$1`,
        [id],
      );
      return this.patientEvent(manager, previous, 'CANCELLED');
    });
  }
  doctorUpdate(
    ...args: [number, number, Record<string, unknown>]
  ): Promise<never> {
    void args;
    return Promise.reject(
      new GoneException('Use the versioned visit workflow'),
    );
  }
  private async activeDoctor(id: number, m: EntityManager) {
    if (
      !(
        await m.query<unknown[]>(
          `SELECT 1 FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' AND active`,
          [id],
        )
      ).length
    )
      throw new VisitError('FOLLOWUP_DOCTOR_INACTIVE');
  }
  // Đối chiếu lượt nguồn và nhận diện lần gửi lại của cùng đề nghị tái khám.
  private async followup(patientId: number, dto: BookingDto, m: EntityManager) {
    if (dto.followupRecommendationId === undefined) {
      if (dto.followupRequestKey !== undefined)
        throw new VisitError('FOLLOWUP_LINK_IMMUTABLE', 400);
      return null;
    }
    if (!dto.followupRequestKey)
      throw new VisitError('FOLLOWUP_LINK_IMMUTABLE', 400);
    const [r] = await m.query<Recommendation[]>(
      `SELECT r.*,to_char(r."fromDate",'YYYY-MM-DD') AS "fromDate",to_char(r."toDate",'YYYY-MM-DD') AS "toDate" FROM followup_recommendation r WHERE id=$1 FOR UPDATE`,
      [dto.followupRecommendationId],
    );
    if (!r || r.patientId !== patientId) throw new NotFoundException();
    const [source] = await m.query<
      { id: number; doctorId: number | null; doctorName: string | null }[]
    >(
      `SELECT a.id,a."doctorId",a."doctorName" FROM appointment a JOIN encounter e ON e."appointmentId"=a.id WHERE a.id=$1 AND a."patientId"=$2 AND a."confirmCondition"=2 AND e."finalizedAt" IS NOT NULL`,
      [r.sourceAppointmentId, patientId],
    );
    if (!source) throw new VisitError('INVALID_VISIT_STATE');
    const [replay] = await m.query<IdRow[]>(
      'SELECT id FROM appointment WHERE "followupRecommendationId"=$1 AND "followupRequestKey"=$2',
      [r.id, dto.followupRequestKey],
    );
    if (replay) {
      const old = await this.record(replay.id, m);
      if ((await attachedSkin(m, old))?.ref !== dto.skinPreviewRef)
        throw new VisitError('FOLLOWUP_REQUEST_REUSED');
      if (
        (old.patientImageId ?? null) !==
        (dto.patientImageId?.toLowerCase() ?? null)
      )
        throw new VisitError('FOLLOWUP_REQUEST_REUSED');
      if (
        old.doctorId !== dto.doctorId ||
        old.apTime.getTime() !== new Date(dto.apTime).getTime() ||
        (old.address ?? '') !== (dto.address ?? '') ||
        (old.note ?? '') !== (dto.note ?? '')
      )
        throw new VisitError('FOLLOWUP_REQUEST_REUSED');
      if (
        (old.aiAssessmentId ?? null) !==
        (dto.symptomSummaryResultId ?? dto.aiAssessmentId ?? null)
      )
        throw new VisitError('FOLLOWUP_REQUEST_REUSED');
      return { existing: replay.id };
    }
    if (
      (
        await m.query<unknown[]>(
          'SELECT 1 FROM appointment WHERE "followupRecommendationId"=$1 AND "confirmCondition" IN (0,1,4)',
          [r.id],
        )
      ).length
    )
      throw new VisitError('FOLLOWUP_ACTIVE');
    await this.activeDoctor(dto.doctorId, m);
    return {
      id: r.id,
      parent: source.id,
      snapshot: {
        sourceAppointmentId: source.id,
        doctorId: source.doctorId,
        doctorName: source.doctorName,
        fromDate: r.fromDate,
        toDate: r.toDate,
        advice: r.advice,
        revision: r.revision,
      },
    };
  }
  async available(patientId: number, value: string, exclude?: number) {
    const time = bookingTime(value);
    clinicBooking(time.wall);
    if (exclude !== undefined)
      await this.owner(exclude, patientId, this.db.manager, false);
    const rows = await this.db.query<PublicDoctor[]>(
      `SELECT d.id,d.name,d.specialty,d.experience,d.description,d.avatar FROM doctor d
      WHERE d."archivedAt" IS NULL AND NOT EXISTS (SELECT 1 FROM live_hold WHERE (target=d.id OR recipient=$3) AND slot=$1::timestamp) AND EXISTS (SELECT 1 FROM "shiftAssignment" sa JOIN shift s ON s.id=sa."shiftId" WHERE sa."doctorId"=d.id AND sa.status='ACTIVE' AND sa."clinicManaged" AND NOT EXISTS(SELECT 1 FROM blocked_assignment b WHERE b.assignment=sa.id)
        AND sa."startTime"<=$1::timestamp AND sa."endTime">=$2::timestamp AND s."startTime"<=$1::timestamp AND s."endTime">=$2::timestamp)
      AND EXISTS(SELECT 1 FROM auth_account ac WHERE ac."doctorId"=d.id AND ac.role='DOCTOR' AND ac.active)
      AND NOT EXISTS (SELECT 1 FROM appointment a WHERE a."confirmCondition" IN (0,1,4) AND a.care IS DISTINCT FROM 'CLOSED'
        AND (a."doctorId"=d.id OR a."patientId"=$3) AND a."apTime"<$2::timestamp AND a."apTime"+interval '15 minutes'>$1::timestamp
        AND ($4::int IS NULL OR a.id<>$4)) ORDER BY d.id`,
      [time.wall, time.endWall, patientId, exclude ?? null],
    );
    return rows;
  }
  // Tổng hợp ca, giờ đã qua và chỗ bận ở thời điểm truy vấn. Chưa giữ chỗ cho người xem.
  async dayAvailability(patientId: number, day: string, exclude?: number) {
    bookingDay(day);
    if (exclude !== undefined)
      await this.owner(exclude, patientId, this.db.manager, false);
    const slots = bookingSlots();
    // One statement gives both selector modes the same snapshot. No other
    // patient's identity, appointment ID or reason leaves this query.
    const rows = await this.db.query<SlotRow[]>(
      `WITH grid AS (
      SELECT t AS time, ($1 || ' ' || t)::timestamp AS start FROM unnest($2::text[]) t
    ) SELECT d.id,d.name,d.specialty,g.time,
      EXISTS(SELECT 1 FROM auth_account ac WHERE ac."doctorId"=d.id AND ac.role='DOCTOR' AND ac.active) AS active,
      EXISTS (SELECT 1 FROM "shiftAssignment" sa JOIN shift s ON s.id=sa."shiftId"
        WHERE sa."doctorId"=d.id AND sa.status='ACTIVE' AND sa."clinicManaged" AND NOT EXISTS(SELECT 1 FROM blocked_assignment b WHERE b.assignment=sa.id)
        AND sa."startTime"<=g.start AND sa."endTime">=g.start+interval '15 minutes'
        AND s."startTime"<=g.start AND s."endTime">=g.start+interval '15 minutes') AS scheduled,
      EXISTS (SELECT 1 FROM appointment a WHERE a."confirmCondition" IN (0,1,4) AND a.care IS DISTINCT FROM 'CLOSED'
        AND (a."doctorId"=d.id OR a."patientId"=$3)
        AND a."apTime"<g.start+interval '15 minutes' AND a."apTime"+interval '15 minutes'>g.start
        AND ($4::int IS NULL OR a.id<>$4)) OR EXISTS(SELECT 1 FROM live_hold WHERE (target=d.id OR recipient=$3) AND slot=g.start) AS occupied
      FROM doctor d CROSS JOIN grid g WHERE d."archivedAt" IS NULL AND EXISTS(SELECT 1 FROM "shiftAssignment" roster WHERE roster."doctorId"=d.id AND roster."clinicManaged" AND roster.status='ACTIVE') ORDER BY d.id,g.time`,
      [day, slots, patientId, exclude ?? null],
    );
    const now = Date.now();
    const doctors = new Map<
      number,
      SlotDoctor & {
        slots: {
          time: string;
          status: 'past' | 'no_shift' | 'booked' | 'free';
        }[];
      }
    >();
    for (const row of rows) {
      if (!doctors.has(row.id))
        doctors.set(row.id, {
          id: row.id,
          name: row.name,
          specialty: row.specialty,
          active: row.active,
          slots: [],
        });
      const instant = new Date(`${day}T${row.time}:00+07:00`).getTime();
      doctors.get(row.id)!.slots.push({
        time: row.time,
        status:
          instant <= now
            ? 'past'
            : !clinicDays().includes(day) ||
                !openDay(day) ||
                !row.scheduled ||
                !row.active
              ? 'no_shift'
              : row.occupied
                ? 'booked'
                : 'free',
      });
    }
    return {
      date: day,
      timezone: 'Asia/Ho_Chi_Minh',
      slotMinutes: SLOT_MINUTES,
      periods: CLINIC.periods,
      doctors: [...doctors.values()],
    };
  }
}
