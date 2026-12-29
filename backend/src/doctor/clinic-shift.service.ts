import { serial } from '../leave/common';
import { Injectable, NotFoundException } from '@nestjs/common';
import { DataSource, EntityManager } from 'typeorm';
import {
  CLINIC,
  clinicDays,
  registerDay,
  ShiftError,
  registrationOption,
} from './clinic-policy';
import type { Principal } from '../auth/access';
type PeriodRow = {
  id: number;
  type: 'morning' | 'afternoon';
  start: string;
  end: string;
};
type Roster = PeriodRow & {
  date: string;
  clinicManaged: boolean;
  status: string | null;
};
@Injectable()
export class ClinicShiftService {
  constructor(private readonly db: DataSource) {}
  private doctor(u: Principal) {
    if (u.role !== 'DOCTOR' || !u.doctorId)
      throw new ShiftError(
        'FORBIDDEN',
        'Chỉ bác sĩ được đăng ký ca của mình.',
        403,
      );
    return u.doctorId;
  }
  // Tuần tự hóa đăng ký cùng ngày để hai yêu cầu không cùng nhận suất thứ ba.
  async lock(m: EntityManager, day: string) {
    await m.query('SELECT pg_advisory_xact_lock(17928865,$1::int)', [
      +day.replaceAll('-', ''),
    ]);
  }
  // Đếm bác sĩ khác nhau, một người đăng ký hai buổi chỉ tính một lần.
  async count(m: EntityManager, day: string) {
    return (
      await m.query<{ n: number }[]>(
        `SELECT count(DISTINCT "doctorId")::int AS n FROM "shiftAssignment" WHERE "clinicManaged" AND status='ACTIVE' AND "startTime">=$1::date AND "startTime"<$1::date+interval '1 day'`,
        [day],
      )
    )[0].n;
  }
  // Trả khả năng đăng ký theo ngày cùng các ca của chính bác sĩ.
  async list(u: Principal) {
    const doctor = this.doctor(u),
      days = clinicDays();
    const own = await this.db.query<Roster[]>(
      `SELECT sa.id,sa.type,sa.status,(SELECT l.kind FROM doctor_leave_request l WHERE l.assignment=sa.id AND l.state='PENDING') AS "leaveKind",(SELECT l.state FROM doctor_leave_request l WHERE l.assignment=sa.id AND l.state IN ('APPROVED','PENDING')) AS "leaveState",sa."clinicManaged",to_char(sa."startTime",'YYYY-MM-DD') AS date,to_char(sa."startTime",'HH24:MI') AS start,to_char(sa."endTime",'HH24:MI') AS "end" FROM "shiftAssignment" sa WHERE sa."doctorId"=$1 AND sa."endTime">=$2::date ORDER BY sa."startTime",sa.id`,
      [doctor, days[0]],
    );
    const roster = await this.db.query<{ date: string; count: number }[]>(
      `SELECT to_char("startTime",'YYYY-MM-DD') AS date,count(DISTINCT "doctorId")::int AS count FROM "shiftAssignment" WHERE "clinicManaged" AND status='ACTIVE' AND "startTime">=$1::date AND "startTime"<$2::date+interval '1 day' GROUP BY 1`,
      [days[0], days[6]],
    );
    const now = new Date();
    const registration = days.map((date) => {
      const assigned = own.filter(
        (a) => a.clinicManaged && a.status === 'ACTIVE' && a.date === date,
      );
      const count = roster.find((r) => r.date === date)?.count ?? 0;
      return {
        date,
        periods: Object.fromEntries(
          ['morning', 'afternoon', 'all'].map((period) => [
            period,
            registrationOption(date, period, assigned, count, now),
          ]),
        ),
      };
    });
    return {
      policy: CLINIC,
      days,
      assignments: own,
      roster,
      serverNow: now.toISOString(),
      registration,
    };
  }
  // Kiểm lại giới hạn và các lịch giữ chỗ khi thay đổi buổi trực.
  async save(u: Principal, day: string, period: string) {
    const doctor = this.doctor(u);
    registerDay(day);
    const periods =
      period === 'all'
        ? CLINIC.periods
        : CLINIC.periods.filter((p) => p.id === period);
    if (!periods.length)
      throw new ShiftError(
        'INVALID_PERIOD',
        'Chọn sáng, chiều hoặc cả ngày.',
        400,
      );
    return this.db.transaction(async (m) => {
      await m.query(serial);
      await this.lock(m, day);
      registerDay(day);
      const [active] = await m.query<unknown[]>(
        `SELECT 1 FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' AND active`,
        [doctor],
      );
      if (!active)
        throw new ShiftError(
          'FORBIDDEN',
          'Tài khoản bác sĩ không hoạt động.',
          403,
        );
      const existing = await m.query<PeriodRow[]>(
        `SELECT id,type,to_char("startTime",'HH24:MI') AS start,to_char("endTime",'HH24:MI') AS "end" FROM "shiftAssignment" WHERE "doctorId"=$1 AND "clinicManaged" AND status='ACTIVE' AND "startTime">=$2::date AND "startTime"<$2::date+interval '1 day' FOR UPDATE`,
        [doctor, day],
      );
      if (!existing.length && (await this.count(m, day)) >= CLINIC.maxDoctors)
        throw new ShiftError(
          'SHIFT_CAPACITY',
          'Ngày này đã đủ 3 bác sĩ khác nhau.',
        );
      const wanted = periods.map((p) => p.id);
      const removed = existing.filter((r) => !wanted.includes(r.type));
      for (const row of removed) {
        if (
          (
            await m.query<unknown[]>(
              `SELECT 1 FROM appointment WHERE "doctorId"=$1 AND "confirmCondition" IN (0,1,4) AND "apTime"<$3::timestamp AND "apTime"+interval '15 minutes'>$2::timestamp UNION ALL SELECT 1 FROM live_hold WHERE target=$1 AND slot>=$2::timestamp AND slot<$3::timestamp UNION ALL SELECT 1 FROM doctor_leave_request l JOIN "shiftAssignment" x ON x.id=l.assignment WHERE x."doctorId"=$1 AND l.state IN ('APPROVED','PENDING') AND x."startTime"=$2::timestamp LIMIT 1`,
              [doctor, `${day} ${row.start}`, `${day} ${row.end}`],
            )
          ).length
        )
          throw new ShiftError(
            'SHIFT_HAS_BOOKINGS',
            'Ca còn lịch giữ chỗ; không thể sửa hoặc hủy.',
          );
      }
      for (const row of removed)
        await m.query(
          `UPDATE "shiftAssignment" SET status='CANCELED' WHERE id=$1`,
          [row.id],
        );
      for (const p of periods) {
        if (existing.some((r) => r.type === p.id)) continue;
        if (new Date(`${day}T${p.start}:00+07:00`).getTime() <= Date.now())
          throw new ShiftError(
            'SHIFT_STARTED',
            'Không đăng ký thêm buổi đã bắt đầu.',
            400,
          );
        const [s] = await m.query<{ id: number }[]>(
          `INSERT INTO shift(type,"startTime","endTime") VALUES($1,$2::timestamp,$3::timestamp) RETURNING id`,
          [p.id, `${day} ${p.start}`, `${day} ${p.end}`],
        );
        await m.query(
          `INSERT INTO "shiftAssignment"("doctorId","shiftId",type,status,"startTime","endTime","clinicManaged") VALUES($1,$2,$3,'ACTIVE',$4::timestamp,$5::timestamp,true)`,
          [doctor, s.id, p.id, `${day} ${p.start}`, `${day} ${p.end}`],
        );
      }
      const count = await this.count(m, day);
      return {
        date: day,
        count,
        warning:
          count < CLINIC.minDoctors ? 'Ngày này chưa đủ 2 bác sĩ.' : null,
      };
    });
  }
  // Chỉ cho hủy ca thuộc người gọi khi không còn vướng lịch cần giữ.
  async cancel(u: Principal, id: number) {
    const doctor = this.doctor(u);
    const [peek] = await this.db.query<{ date: string }[]>(
      `SELECT to_char("startTime",'YYYY-MM-DD') AS date FROM "shiftAssignment" WHERE id=$1 AND "doctorId"=$2 AND "clinicManaged"`,
      [id, doctor],
    );
    if (!peek) throw new NotFoundException();
    registerDay(peek.date);
    return this.db.transaction(async (m) => {
      await m.query(serial);
      await this.lock(m, peek.date);
      const [r] = await m.query<Roster[]>(
        `SELECT *,to_char("startTime",'YYYY-MM-DD HH24:MI:SS') AS start,to_char("endTime",'YYYY-MM-DD HH24:MI:SS') AS "end" FROM "shiftAssignment" WHERE id=$1 AND "doctorId"=$2 AND "clinicManaged" FOR UPDATE`,
        [id, doctor],
      );
      if (!r) throw new NotFoundException();
      if (r.status === 'ACTIVE') {
        if (
          (
            await m.query<unknown[]>(
              `SELECT 1 FROM appointment WHERE "doctorId"=$1 AND "confirmCondition" IN (0,1,4) AND "apTime"<$3::timestamp AND "apTime"+interval '15 minutes'>$2::timestamp UNION ALL SELECT 1 FROM live_hold WHERE target=$1 AND slot>=$2::timestamp AND slot<$3::timestamp UNION ALL SELECT 1 FROM doctor_leave_request l JOIN "shiftAssignment" x ON x.id=l.assignment WHERE x."doctorId"=$1 AND l.state IN ('APPROVED','PENDING') AND x."startTime"=$2::timestamp LIMIT 1`,
              [doctor, r.start, r.end],
            )
          ).length
        )
          throw new ShiftError(
            'SHIFT_HAS_BOOKINGS',
            'Ca còn lịch giữ chỗ; không thể hủy.',
          );
        await m.query(
          `UPDATE "shiftAssignment" SET status='CANCELED' WHERE id=$1`,
          [id],
        );
      }
      const count = await this.count(m, peek.date);
      return {
        count,
        warning: count < 2 ? 'Ngày này chưa đủ 2 bác sĩ.' : null,
      };
    });
  }
}
