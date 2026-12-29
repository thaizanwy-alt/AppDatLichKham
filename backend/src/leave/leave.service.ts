import {
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { DataSource } from 'typeorm';
import type { Principal } from '../auth/access';
import { phaseSql } from '../visits/workflow';
import { ReassignmentService } from './reassignment.service';

import { serial, doctor, check, audit } from './common';
const match = `a."doctorId"=s."doctorId" AND a."apTime">=s."startTime" AND a."apTime"<s."endTime" AND a."confirmCondition" IN (0,1,4) AND a.care IS DISTINCT FROM 'CLOSED' AND NOT EXISTS(SELECT 1 FROM appointment_reassignment c WHERE c.booking=a.id AND c.state IN ('OPEN','SPECIAL'))`;
const period = `s.id AS assignment,s."doctorId" AS doctor,to_char(s."startTime",'YYYY-MM-DD') AS day,to_char(s."startTime",'HH24:MI') AS start,to_char(s."endTime",'HH24:MI') AS finish,
(SELECT count(*)::int FROM appointment a WHERE ${match}) AS affected`;
const valid = `s."clinicManaged" AND s.status='ACTIVE' AND s."endTime">clock_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh'`;
type Row = { id: number; doctor: number; state: string; valid: boolean };
@Injectable()
export class LeaveService {
  constructor(
    private db: DataSource,
    private changes: ReassignmentService,
  ) {}
  async alerts(u: Principal) {
    const recipient = u.role === 'ADMIN' ? null : doctor(u);
    return this.db.query<unknown[]>(
      `SELECT h.id,h.action,h.created,h.leave_id,c.booking,h.result FROM coordination_history h LEFT JOIN appointment_reassignment c ON c.id=h.coordination LEFT JOIN doctor_leave_request l ON l.id=h.leave_id JOIN "shiftAssignment" s ON s.id=l.assignment WHERE ($1::int IS NULL OR h.notify=$1 OR s."doctorId"=$1) ORDER BY h.id DESC LIMIT 50`,
      [recipient],
    );
  }
  async shifts(u: Principal) {
    return this.db.query<unknown[]>(
      `SELECT ${period} FROM "shiftAssignment" s WHERE s."doctorId"=$1 AND ${valid} AND NOT EXISTS(SELECT 1 FROM doctor_leave_request l WHERE l.assignment=s.id AND l.state IN ('PENDING','APPROVED')) ORDER BY s."startTime"`,
      [doctor(u)],
    );
  }
  async list(
    u: Principal,
    q: {
      day?: string;
      search?: string;
      kind?: string;
      state?: string;
      page?: number;
    },
    id?: number,
  ) {
    const own = u.role === 'ADMIN' ? null : doctor(u);
    const rows = await this.db.query<Row[]>(
      `SELECT l.*,d.name,d.specialty,${period},(${valid}) AS valid,count(*) over()::int AS total,
 (SELECT count(*)::int FROM appointment_reassignment WHERE leave_id=l.id) AS impacted
 FROM doctor_leave_request l JOIN "shiftAssignment" s ON s.id=l.assignment JOIN doctor d ON d.id=s."doctorId"
 WHERE ($1::int IS NULL OR d.id=$1) AND ($2::int IS NULL OR l.id=$2) AND ($3::text IS NULL OR to_char(s."startTime",'YYYY-MM-DD')=$3)
 AND ($4::text IS NULL OR l.kind=$4) AND ($5::text IS NULL OR l.state=$5) AND d.name ILIKE '%'||$6||'%' ORDER BY l.id DESC LIMIT 15 OFFSET $7`,
      [
        own,
        id,
        q.day,
        q.kind,
        q.state,
        q.search?.trim() ?? '',
        ((q.page ?? 1) - 1) * 15,
      ],
    );
    if (!id) return rows;
    if (!rows.length) throw new NotFoundException();
    const history = await this.db.query<unknown[]>(
      `SELECT action,created,prior,result FROM coordination_history WHERE leave_id=$1 ORDER BY id`,
      [id],
    );
    const bookings = await this.db.query<unknown[]>(
      `SELECT a.id,${phaseSql} AS phase,to_char(a."apTime",'HH24:MI') AS time FROM "shiftAssignment" s JOIN appointment a ON ${match} WHERE s.id=(SELECT assignment FROM doctor_leave_request WHERE id=$1) ORDER BY a."apTime"`,
      [id],
    );
    return { ...rows[0], history, bookings };
  }
  // Ràng buộc đơn nghỉ với ca của bác sĩ gửi yêu cầu.
  async submit(
    u: Principal,
    b: { assignment: number; kind: string; reason: string; note?: string },
  ) {
    return this.db.transaction(async (m) => {
      await m.query(serial);
      const [s] = await m.query<Row[]>(
        `SELECT s."doctorId" AS doctor,(${valid}) AS valid FROM "shiftAssignment" s WHERE s.id=$1 FOR UPDATE`,
        [b.assignment],
      );
      if (!s || s.doctor !== doctor(u)) throw new ForbiddenException();
      check(
        s.valid &&
          !(
            await m.query<unknown[]>(
              `SELECT 1 FROM doctor_leave_request WHERE assignment=$1 AND state IN ('APPROVED','PENDING')`,
              [b.assignment],
            )
          ).length,
      );
      const [r] = await m.query<Row[]>(
        `INSERT INTO doctor_leave_request(assignment,kind,reason,note) VALUES($1,$2,$3,$4) RETURNING id,state`,
        [b.assignment, b.kind, b.reason.trim(), b.note?.trim()],
      );
      await audit(m, u, r.id, 'SUBMITTED', null, r.state);
      return r;
    });
  }
  // Kiểm lại trạng thái đơn khi rút, duyệt hoặc từ chối để tránh xử lý hai lần.
  async decide(
    u: Principal,
    id: number,
    state: 'APPROVED' | 'REJECTED' | 'WITHDRAWN',
    reason?: string,
  ) {
    return this.db.transaction(async (m) => {
      await m.query(serial);
      const [r] = await m.query<Row[]>(
        `SELECT l.state,s."doctorId" AS doctor,(${valid}) AS valid FROM doctor_leave_request l JOIN "shiftAssignment" s ON s.id=l.assignment WHERE l.id=$1 FOR UPDATE OF s,l`,
        [id],
      );
      if (!r) throw new NotFoundException();
      if (state === 'WITHDRAWN' ? doctor(u) !== r.doctor : u.role !== 'ADMIN')
        throw new ForbiddenException();
      check(
        r.state === 'PENDING' &&
          (state !== 'APPROVED' || r.valid) &&
          (state !== 'REJECTED' || reason?.trim()),
      );
      await m.query(
        `UPDATE doctor_leave_request SET state=$2,rejection=$3,decided=clock_timestamp(),processor=$4 WHERE id=$1`,
        [id, state, reason?.trim(), u.id],
      );
      await audit(m, u, id, state, r.state, state, null, reason, r.doctor);
      if (state === 'APPROVED') {
        const rows = await m.query<{ id: number; special: boolean }[]>(
          `SELECT a.id,(a."checkedInAt" IS NOT NULL OR a."startedAt" IS NOT NULL OR EXISTS(SELECT 1 FROM encounter WHERE "appointmentId"=a.id)) AS special FROM "shiftAssignment" s JOIN appointment a ON ${match} WHERE s.id=(SELECT assignment FROM doctor_leave_request WHERE id=$1) ORDER BY a.id FOR UPDATE OF a`,
          [id],
        );
        for (const a of rows)
          await this.changes.impact(m, u, id, a.id, a.special);
      }
      return { id, state };
    });
  }
}
