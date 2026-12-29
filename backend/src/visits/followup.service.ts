import {
  Injectable,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import { DataSource } from 'typeorm';
import { Principal } from '../auth/access';
import { bookingDay } from '../booking/booking.rules';
import { VisitError } from './visit.rules';
import { FollowupProposalDto, EditFollowupDto } from './followup.dto';
export function proposalContent(dto: FollowupProposalDto, now = new Date()) {
  try {
    bookingDay(dto.fromDate);
    bookingDay(dto.toDate);
  } catch {
    throw new VisitError('INVALID_FOLLOWUP', 400);
  }
  const today = new Date(now.getTime() + 7 * 3600000)
      .toISOString()
      .slice(0, 10),
    advice = dto.advice.trim();
  if (
    dto.fromDate < today ||
    dto.toDate < dto.fromDate ||
    !advice ||
    advice.length > 4000
  )
    throw new VisitError('INVALID_FOLLOWUP', 400);
  return { fromDate: dto.fromDate, toDate: dto.toDate, advice };
}
type Proposal = {
  id: number;
  sourceAppointmentId: number;
  patientId: number;
  doctorId: number;
  fromDate: string;
  toDate: string;
  advice: string;
  revision: number;
  createdAt: Date;
  updatedAt: Date;
  doctorName: string;
};
export const proposalProjection = `SELECT r.id,r."sourceAppointmentId",r."patientId",r."doctorId",to_char(r."fromDate",'YYYY-MM-DD') AS "fromDate",to_char(r."toDate",'YYYY-MM-DD') AS "toDate",r.advice,r.revision,r."createdAt",r."updatedAt",d.name AS "doctorName" FROM followup_recommendation r JOIN doctor d ON d.id=r."doctorId"`;
@Injectable()
export class FollowupService {
  constructor(private readonly db: DataSource) {}
  // Lưu đề nghị gắn với lượt nguồn và xử lý thông báo trong cùng giao dịch.
  async save(
    source: number,
    user: Principal,
    dto: FollowupProposalDto | EditFollowupDto,
    edit = false,
  ) {
    if (user.role !== 'DOCTOR') throw new ForbiddenException();
    const value = proposalContent(dto);
    return this.db.transaction(async (m) => {
      const [a] = await m.query<
        {
          id: number;
          patientId: number | null;
          doctorId: number | null;
          confirmCondition: number | null;
        }[]
      >(
        'SELECT id,"patientId","doctorId","confirmCondition" FROM appointment WHERE id=$1 FOR SHARE',
        [source],
      );
      if (!a || a.doctorId !== user.doctorId) throw new NotFoundException();
      const [e] = await m.query<{ finalizedAt: Date | null }[]>(
        'SELECT "finalizedAt" FROM encounter WHERE "appointmentId"=$1',
        [source],
      );
      if (a.confirmCondition !== 2 || !e?.finalizedAt)
        throw new VisitError('INVALID_VISIT_STATE');
      // Serializes first creation too, without writing the frozen source row.
      await m.query('SELECT pg_advisory_xact_lock(17928864,$1)', [source]);
      const [existing] = await m.query<Proposal[]>(
        proposalProjection +
          ' WHERE r."sourceAppointmentId"=$1 FOR UPDATE OF r',
        [source],
      );
      const same =
        existing &&
        existing.fromDate === value.fromDate &&
        existing.toDate === value.toDate &&
        existing.advice === value.advice;
      if (same) return existing;
      let id: number, revision: number;
      if (existing) {
        if (!edit) throw new VisitError('FOLLOWUP_EXISTS');
        if (existing.revision !== (dto as EditFollowupDto).expectedRevision)
          throw new VisitError('STALE_APPOINTMENT');
        await m.query(
          'UPDATE followup_recommendation SET "fromDate"=$2::date,"toDate"=$3::date,advice=$4,revision=revision+1,"updatedAt"=CURRENT_TIMESTAMP WHERE id=$1',
          [existing.id, value.fromDate, value.toDate, value.advice],
        );
        id = existing.id;
        revision = existing.revision + 1;
      } else {
        if (edit) throw new NotFoundException();
        const [row] = await m.query<{ id: number }[]>(
          'INSERT INTO followup_recommendation ("sourceAppointmentId","patientId","doctorId","fromDate","toDate",advice) VALUES($1,$2,$3,$4::date,$5::date,$6) RETURNING id',
          [
            source,
            a.patientId,
            user.doctorId,
            value.fromDate,
            value.toDate,
            value.advice,
          ],
        );
        id = row.id;
        revision = 0;
      }
      await m.query(
        `INSERT INTO patient_notification ("patientId","appointmentId",type,"recommendationId","recommendationRevision") VALUES($1,$2,'FOLLOWUP_PROPOSED',$3,$4)`,
        [a.patientId, source, id, revision],
      );
      return (
        await m.query<Proposal[]>(proposalProjection + ' WHERE r.id=$1', [id])
      )[0];
    });
  }
  // Đối chiếu người xem trước khi cung cấp dữ liệu để đặt tái khám.
  async read(id: number, user: Principal) {
    const [row] = await this.db.query<Proposal[]>(
      proposalProjection + ' WHERE r.id=$1',
      [id],
    );
    if (
      !row ||
      !(
        (user.role === 'PATIENT' && row.patientId === user.patientId) ||
        (user.role === 'DOCTOR' && row.doctorId === user.doctorId)
      )
    )
      throw new NotFoundException();
    const appointments = await this.db.query<
      {
        id: number;
        doctorId: number | null;
        doctorName: string | null;
        apTime: string;
        confirmCondition: number | null;
      }[]
    >(
      `SELECT id,"doctorId","doctorName",to_char("apTime",'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS "apTime","confirmCondition" FROM appointment WHERE "followupRecommendationId"=$1 ORDER BY id`,
      [id],
    );
    const [active] = await this.db.query<{ active: boolean }[]>(
      `SELECT EXISTS(SELECT 1 FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' AND active) AS active`,
      [row.doctorId],
    );
    return { ...row, doctorActive: active.active, appointments };
  }
}
