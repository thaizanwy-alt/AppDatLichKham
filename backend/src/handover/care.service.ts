import {
  Injectable,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import { DataSource, EntityManager } from 'typeorm';
import { createHash } from 'node:crypto';
import type { Principal } from '../auth/access';
import { serial, check, doctor } from '../leave/common';
import { suitable, ReassignmentService } from '../leave/reassignment.service';
import { clinicClock } from '../visits/workflow';
import { BookingService, BookedVisit } from '../booking/booking.service';

type Input = {
  revision: number;
  reason?: string;
  note?: string;
  target?: number;
  observations?: string;
  conclusion?: string;
  instructions?: string;
};
export const operations = [
  'pause',
  'request',
  'resume',
  'offer',
  'withdraw',
  'consent',
  'other',
  'support',
  'accept',
  'decline',
  'close',
];
// Kiểm cặp trạng thái và thao tác để phân biệt đề xuất, đồng ý và tiếp nhận thực sự.
export function nextCare(
  action: string,
  state: string | null,
  started: boolean,
) {
  switch (action) {
    case 'pause':
      check(started && !state);
      return 'PAUSED';
    case 'request':
      check(state === 'PAUSED' || (!started && !state));
      return 'REQUEST';
    case 'resume':
      check(started && state === 'PAUSED');
      return null;
    case 'offer':
      check(
        (!started && !state) ||
          ['PAUSED', 'REQUEST', 'SUPPORT'].includes(state ?? ''),
      );
      return 'PATIENT';
    case 'consent':
      check(state === 'PATIENT');
      return 'DOCTOR';
    case 'support':
      check(state && state !== 'CLOSED' && state !== 'SUPPORT');
      return 'SUPPORT';
    case 'close':
      check(state === 'SUPPORT');
      return 'CLOSED';
    case 'other':
      check(state === 'PATIENT');
      return 'REQUEST';
    case 'withdraw':
      check(
        state === 'PATIENT' ||
          state === 'DOCTOR' ||
          state === 'REQUEST' ||
          state === 'SUPPORT',
      );
      return started ? 'PAUSED' : null;
    case 'accept':
    case 'decline':
      check(state === 'DOCTOR');
      return action === 'decline' ? 'REQUEST' : started ? 'PAUSED' : null;
    default:
      throw new NotFoundException();
  }
}
// Giữ dấu vết người viết trước khi thay đổi quyền tiếp tục lượt khám.
export async function snapshot(
  m: EntityManager,
  id: number,
  revision: number,
  author: number,
) {
  await m.query(
    `INSERT INTO encounter_revision(booking,revision,author,observations,conclusion,instructions) SELECT "appointmentId",$2,$3,observations,conclusion,instructions FROM encounter WHERE "appointmentId"=$1`,
    [id, revision, author],
  );
}
const open = `a."confirmCondition" IN (0,1,4) AND a.care IS DISTINCT FROM 'CLOSED'`;
export async function impact(m: EntityManager, id: number) {
  return m.query<{ id: number; kind: string }[]>(
    `SELECT a.id,CASE WHEN a.target=$1 THEN 'INCOMING' WHEN a.care IS NOT NULL THEN a.care WHEN a."startedAt" IS NOT NULL THEN 'ACTIVE' WHEN a."checkedInAt" IS NOT NULL THEN 'CHECKED' WHEN a."confirmCondition"=0 THEN 'PENDING' ELSE 'CONFIRMED' END AS kind FROM appointment a WHERE (a."doctorId"=$1 OR a.target=$1) AND ${open}
UNION ALL SELECT c.booking,'HOLD' FROM live_hold h JOIN appointment_reassignment c ON c.id=h.coordination WHERE h.target=$1 OR c.original=$1`,
    [id],
  );
}
const end = `coalesce((select max(s."endTime") from "shiftAssignment" s where s.status='ACTIVE' and s."doctorId"=a."doctorId" and a."apTime">=s."startTime" and a."apTime"<s."endTime"),a."apTime"+interval '15 minutes') AT TIME ZONE 'Asia/Ho_Chi_Minh'`;
@Injectable()
export class CareService {
  constructor(
    private db: DataSource,
    private bookings: BookingService,
    private changes: ReassignmentService,
  ) {}
  locks(id: number) {
    return impact(this.db.manager, id);
  }
  // Giới hạn hàng chờ theo người gọi để không lộ các lượt không liên quan.
  async queue(u: Principal, id?: number) {
    const minimal = u.role === 'DOCTOR';
    const rows = await this.db.query<
      {
        id: number;
        doctorId: number;
        target: number;
        care: string;
        revision: number;
        patientName?: string;
        patientId?: number;
      }[]
    >(
      `SELECT a.id,a.revision,a.care,a.target,a."doctorId",a."doctorName",t.name AS replacement,d.specialty,a."startedAt",a."checkedInAt",a."pausedAt",a."careUpdated",greatest(0,floor(extract(epoch from ($5::timestamptz-a."careUpdated"))/60))::int AS "waitingMinutes",
CASE WHEN $1='ADMIN' OR a."doctorId"=$2 THEN p.name END AS "patientName",
a."apTime" AT TIME ZONE 'Asia/Ho_Chi_Minh' AS "apTime",a."confirmCondition",${end}<=$5 AS overdue,
EXISTS(SELECT 1 FROM appointment_event e WHERE e."appointmentId"=a.id AND action='HAND_ACCEPT') AS transferred
FROM appointment a JOIN doctor d ON d.id=a."doctorId" JOIN patient p ON p.id=a."patientId" LEFT JOIN doctor t ON t.id=a.target
WHERE ($4::int IS NULL OR a.id=$4) AND ($1='ADMIN' OR ($1='PATIENT' AND a."patientId"=$3 AND a."checkedInAt" IS NOT NULL) OR ($1='DOCTOR' AND (a."doctorId"=$2 OR (a.target=$2 AND a.care='DOCTOR'))))
AND ((${open} AND (a."checkedInAt" IS NOT NULL OR ${end}<=$5 OR $4 IS NOT NULL)) OR EXISTS(SELECT 1 FROM appointment_event e WHERE e."appointmentId"=a.id AND e.action IN ('HAND_ACCEPT','HAND_CLOSE'))) ORDER BY a."careUpdated" DESC NULLS LAST,a.id DESC`,
      [u.role, u.doctorId, u.patientId, id, clinicClock.now()],
    );
    if (id && !rows.length) throw new NotFoundException();
    const data = rows.map((r) =>
      minimal && r.doctorId !== u.doctorId
        ? { id: r.id, revision: r.revision, care: r.care, incoming: true }
        : r,
    );
    return id ? data[0] : data;
  }
  // Xét bác sĩ có thể nhận lượt đang dở theo điều kiện điều phối hiện tại.
  private async options(m: EntityManager, a: BookedVisit) {
    const rows = await m.query<
      { id: number; name: string; field: string; specialty: string }[]
    >(
      `SELECT d.id,d.name,d.specialty,old.specialty AS field FROM doctor d JOIN doctor old ON old.id=$1 JOIN auth_account ac ON ac."doctorId"=d.id AND ac.active AND ac.role='DOCTOR'
CROSS JOIN (SELECT $2::timestamptz AT TIME ZONE 'Asia/Ho_Chi_Minh' AS localtimevn) x
WHERE d.id<>old.id AND d."archivedAt" IS NULL AND EXISTS(SELECT 1 FROM "shiftAssignment" s JOIN shift sh ON s."shiftId"=sh.id WHERE s."doctorId"=d.id AND s."clinicManaged" AND s.status='ACTIVE' AND greatest(s."startTime",sh."startTime")<=x.localtimevn AND least(s."endTime",sh."endTime")>x.localtimevn AND NOT EXISTS(SELECT 1 FROM blocked_assignment WHERE assignment=s.id))
AND NOT EXISTS(SELECT 1 FROM appointment a WHERE a.id<>$3 AND ${open} AND (a.target=d.id OR (a."doctorId"=d.id AND (a."checkedInAt" IS NOT NULL OR a."apTime"=$4::timestamp OR (a."apTime"<x.localtimevn+interval '15 min' AND a."apTime"+interval '15 min'>x.localtimevn)))))
AND NOT EXISTS(SELECT 1 FROM live_hold WHERE target=d.id AND (slot=$4::timestamp OR (slot<x.localtimevn+interval '15 min' AND slot+interval '15 min'>x.localtimevn)))`,
      [
        a.doctorId,
        clinicClock.now(),
        a.id,
        new Date(a.apTime.getTime() + 25200000).toISOString().slice(0, 19),
      ],
    );
    return rows.filter((d) =>
      suitable(a.doctorId, d.field, '', d.id, d.specialty, ''),
    );
  }
  async candidates(id: number) {
    return this.options(this.db.manager, await this.bookings.record(id));
  }
  private async save(
    m: EntityManager,
    u: Principal,
    a: BookedVisit,
    action: string,
    state: string | null,
    target: number | null,
    newDoctor?: { id: number; name: string },
  ) {
    const now = clinicClock.now();
    const code = ['pause', 'resume'].includes(action)
      ? action.toUpperCase()
      : 'HAND_' + action.toUpperCase();
    await m.query(
      `UPDATE appointment SET revision=revision+1,care=$2,target=$3,"careUpdated"=$4,"pausedAt"=CASE WHEN $5 IN ('pause','lock') AND "startedAt" IS NOT NULL THEN $4 ELSE "pausedAt" END,"doctorId"=coalesce($6,"doctorId"),"doctorName"=coalesce($7,"doctorName") WHERE id=$1`,
      [a.id, state, target, now, action, newDoctor?.id, newDoctor?.name],
    );
    if (newDoctor || state === 'CLOSED')
      await m.query(
        `UPDATE appointment_reassignment SET state='DONE',updated=clock_timestamp(),version=version+1 WHERE booking=$1 AND state='SPECIAL'`,
        [a.id],
      );
    const [e] = await m.query<{ id: number }[]>(
      `INSERT INTO appointment_event("appointmentId","doctorId","fromRevision",action,"payloadHash","createdAt",actor,"nextDoctor","beforeSlot","afterSlot") VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING id`,
      [
        a.id,
        a.doctorId,
        a.revision,
        code,
        createHash('sha256')
          .update(code + ':' + a.id + ':' + a.revision)
          .digest('hex'),
        now,
        u.id,
        target ?? newDoctor?.id ?? a.target,
        JSON.stringify({ care: a.care, doctorId: a.doctorId }),
        JSON.stringify({ care: state, doctorId: newDoctor?.id ?? a.doctorId }),
      ],
    );
    await m.query(
      `INSERT INTO patient_notification("patientId","appointmentId","eventId",type) VALUES($1,$2,$3,$4)`,
      [a.patientId, a.id, e.id, code],
    );
    return { id: a.id, revision: a.revision + 1, care: state };
  }
  // Kiểm lại quyền và revision trong giao dịch trước khi thay người phụ trách.
  async act(u: Principal, id: number, action: string, b: Input) {
    return this.db.transaction(async (m) => {
      await m.query(serial);
      const a = await this.bookings.record(id, m, true);
      const role = ['pause', 'resume', 'request', 'accept', 'decline'].includes(
        action,
      )
        ? 'DOCTOR'
        : ['consent', 'other', 'support'].includes(action)
          ? 'PATIENT'
          : 'ADMIN';
      if (role !== u.role) throw new ForbiddenException();
      if (role === 'DOCTOR') {
        const d = doctor(u);
        if (
          d !== (['accept', 'decline'].includes(action) ? a.target : a.doctorId)
        )
          throw new NotFoundException();
        check(
          (
            await m.query<unknown[]>(
              'SELECT 1 FROM auth_account WHERE id=$1 AND active FOR SHARE',
              [u.id],
            )
          ).length,
        );
      }
      if (role === 'PATIENT' && a.patientId !== u.patientId)
        throw new NotFoundException();
      check(
        a.revision === b.revision &&
          a.checkedInAt &&
          [1, 4].includes(a.confirmCondition ?? 0),
      );
      const next = nextCare(action, a.care, !!a.startedAt);
      if (['pause', 'close'].includes(action)) {
        check(b.reason?.trim());
        await m.query(
          'INSERT INTO care_internal(booking,actor,doctor,action,reason,note) VALUES($1,$2,$3,$4,$5,$6)',
          [id, u.id, a.doctorId, action, b.reason, b.note],
        );
      }
      if (action === 'pause') {
        check(
          [b.observations, b.conclusion, b.instructions].every(
            (x) => typeof x === 'string',
          ),
        );
        await m.query(
          `INSERT INTO encounter("appointmentId",observations,conclusion,instructions) VALUES($1,$2,$3,$4) ON CONFLICT ("appointmentId") DO UPDATE SET observations=excluded.observations,conclusion=excluded.conclusion,instructions=excluded.instructions`,
          [id, b.observations, b.conclusion, b.instructions],
        );
        await snapshot(m, id, a.revision + 1, doctor(u));
      }
      if (action === 'resume')
        check(
          !(
            await m.query<unknown[]>(
              `SELECT 1 FROM appointment a WHERE a.id<>$1 AND a."doctorId"=$2 AND a."startedAt" IS NOT NULL AND ${open} AND care IS NULL`,
              [id, a.doctorId],
            )
          ).length,
        );
      const target = action === 'offer' ? b.target : a.target;
      const candidate = ['offer', 'consent', 'accept'].includes(action)
        ? (await this.options(m, a)).find((d) => d.id === target)
        : undefined;
      if (['offer', 'consent', 'accept'].includes(action)) check(candidate);
      return this.save(
        m,
        u,
        a,
        action,
        next,
        next === 'PATIENT' || next === 'DOCTOR' ? (target ?? null) : null,
        action === 'accept' ? candidate : undefined,
      );
    });
  }
  // Khóa tài khoản và bảo toàn lượt cần điều phối thay vì bỏ các bản nháp đang có.
  async emergency(u: Principal, id: number, reason: string) {
    if (u.role !== 'ADMIN') throw new ForbiddenException();
    return this.db.transaction(async (m) => {
      await m.query(serial);
      check(reason.trim());
      const [account] = await m.query<{ id: string }[]>(
        `SELECT id FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' AND active FOR UPDATE`,
        [id],
      );
      check(account);
      await m.query('UPDATE auth_account SET active=false WHERE id=$1', [
        account.id,
      ]);
      await m.query(
        "INSERT INTO care_internal(actor,doctor,action,reason) VALUES($1,$2,'LOCK',$3)",
        [u.id, id, reason],
      );
      const offers = await m.query<
        { id: number; leave_id: number; booking: number }[]
      >(
        `SELECT c.* FROM live_hold h JOIN appointment_reassignment c ON c.id=h.coordination WHERE h.target=$1 OR c.original=$1`,
        [id],
      );
      for (const c of offers)
        await this.changes.release(m, u, c.id, c.booking, c.leave_id);
      const affected = await impact(m, id);
      for (const r of affected) {
        const a = await this.bookings.record(r.id, m, true);
        if (a.checkedInAt)
          await this.save(
            m,
            u,
            a,
            'lock',
            a.care === 'SUPPORT'
              ? 'SUPPORT'
              : a.doctorId === id &&
                  a.startedAt &&
                  (!a.care || a.care === 'PAUSED')
                ? 'PAUSED'
                : 'REQUEST',
            null,
          );
        else if (!a.coordination)
          await this.changes.impact(m, u, null, r.id, false);
      }
      return { affected: affected.length };
    });
  }
}
