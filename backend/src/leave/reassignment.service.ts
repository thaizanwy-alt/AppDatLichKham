import {
  Injectable,
  NotFoundException,
  ForbiddenException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import { DataSource, EntityManager } from 'typeorm';
import { BookingService, BookedVisit } from '../booking/booking.service';
import { bookingTime } from '../booking/booking.rules';
import type { Principal } from '../auth/access';
import { audit, serial, check } from './common';

export function suitable(
  original: number,
  specialty: string | null,
  oldDay: string,
  target: number,
  field: string | null,
  day: string,
) {
  if (original === target) return oldDay !== day;
  const key = specialty?.trim().toLowerCase();
  return (
    !!key &&
    /\p{L}/u.test(key) &&
    !/(chưa|không rõ|unknown|n\/a|khác|đang cập nhật)/u.test(key) &&
    key === field?.trim().toLowerCase()
  );
}
export function holdMinutes(
  raw = process.env.REASSIGNMENT_HOLD_MINUTES ?? '30',
) {
  if (!/^[1-9]\d{0,3}$/.test(raw) || +raw > 1440)
    throw Error('Invalid REASSIGNMENT_HOLD_MINUTES');
  return +raw;
}
type Case = {
  id: number;
  booking: number;
  leave_id: number;
  original: number;
  specialty: string;
  previous: string;
  version: number;
  state: string;
  status: string;
  offer: number;
  target: number;
  slot: string;
  patient: number;
};
const projection = `SELECT c.id,c.booking,c.version,c.original,c.state,c.leave_id,c.updated,d.name,d.specialty,
 to_char(c.previous,'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS previous,
 a."patientId" AS patient,p.name AS "patientName",o.id AS offer,o.target,t.name AS replacement,t.specialty AS field,
 to_char(o.slot,'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS slot,o.expires,
 CASE WHEN c.state!='OPEN' THEN c.state WHEN o.state='SENT' AND o.expires<=clock_timestamp() THEN 'EXPIRED' ELSE coalesce(o.state,'OPEN') END AS status
 FROM appointment_reassignment c JOIN appointment a ON a.id=c.booking JOIN patient p ON p.id=a."patientId" JOIN doctor d ON d.id=c.original
 LEFT JOIN LATERAL (SELECT * FROM appointment_reassignment_offer WHERE coordination=c.id ORDER BY id DESC LIMIT 1) o ON true LEFT JOIN doctor t ON t.id=o.target`;
type Change = {
  version: number;
  doctorId?: number;
  apTime?: string;
  reason?: string;
};
@Injectable()
export class ReassignmentService {
  private readonly minutes = holdMinutes();
  constructor(
    private db: DataSource,
    private bookings: BookingService,
  ) {}
  // Xác định lịch chịu ảnh hưởng trước khi phân lại chỗ khám.
  async impact(
    m: EntityManager,
    u: Principal,
    leave: number | null,
    id: number,
    special: boolean,
  ) {
    const before = await this.bookings.record(id, m, true);
    const state = special ? 'SPECIAL' : 'OPEN';
    const [entry] = await m.query<Case[]>(
      `INSERT INTO appointment_reassignment(leave_id,booking,original,previous,state) SELECT $1,id,"doctorId","apTime",$3 FROM appointment WHERE id=$2 RETURNING id`,
      [leave, id, state],
    );
    await audit(m, u, leave, 'LEAVE_IMPACT', null, state, entry.id);
    if (!special) await this.event(m, before, 'LEAVE_IMPACT');
  }
  // Giải phóng chỗ tạm để không chặn đặt lịch sau khi đề nghị hết hiệu lực.
  async release(
    m: EntityManager,
    u: Principal,
    id: number,
    booking: number,
    leave: number | null,
  ) {
    const a = await this.bookings.record(booking, m, true);
    await m.query(
      "UPDATE appointment_reassignment_offer SET state='REVOKED' WHERE coordination=$1 AND state='SENT' AND expires>clock_timestamp()",
      [id],
    );
    await m.query(
      'UPDATE appointment_reassignment SET version=version+1, updated=clock_timestamp() WHERE id=$1',
      [id],
    );
    await audit(m, u, leave, 'OFFER_REVOKED', 'SENT', 'REVOKED', id);
    await this.event(m, a, 'OFFER_REVOKED');
  }
  private async event(m: EntityManager, b: BookedVisit, action: string) {
    await m.query('UPDATE appointment SET revision=revision+1 WHERE id=$1', [
      b.id,
    ]);
    const after = await this.bookings.record(b.id, m);
    const snapshot = (v: BookedVisit) =>
      JSON.stringify({
        doctorId: v.doctorId,
        apTime: v.apTime,
        status: v.confirmCondition,
      });
    const hash = createHash('sha256')
      .update(action + snapshot(b) + snapshot(after))
      .digest('hex');
    const [e] = await m.query<{ id: number }[]>(
      `INSERT INTO appointment_event ("appointmentId","doctorId","fromRevision",action,"payloadHash","beforeSlot","afterSlot") VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
      [
        b.id,
        b.doctorId,
        b.revision,
        action,
        hash,
        snapshot(b),
        snapshot(after),
      ],
    );
    await m.query(
      `INSERT INTO patient_notification("appointmentId","patientId","eventId",type) VALUES($1,$2,$3,$4)`,
      [b.id, b.patientId, e.id, action],
    );
  }
  list(leave?: number) {
    return this.db.query<Case[]>(
      projection +
        ' WHERE ($1::int IS NULL OR c.leave_id=$1) ORDER BY c.updated DESC,c.id DESC',
      [leave],
    );
  }
  async get(id: number, u: Principal, m = this.db.manager, lock = false) {
    const [c] = await m.query<Case[]>(
      projection + ' WHERE c.id=$1' + (lock ? ' FOR UPDATE OF c' : ''),
      [id],
    );
    if (
      !c ||
      (u.role !== 'ADMIN' &&
        (u.role !== 'PATIENT' || !u.patientId || u.patientId !== c.patient))
    )
      throw new NotFoundException();
    return c;
  }
  async detail(id: number, u: Principal) {
    const c = await this.get(id, u);
    if (u.role !== 'ADMIN') return c;
    const history = await this.db.query<unknown[]>(
      `SELECT action,prior,result,created,detail FROM coordination_history WHERE coordination=$1 ORDER BY id`,
      [id],
    );
    const offers = await this.db.query<unknown[]>(
      `SELECT d.name,to_char(o.slot,'DD/MM/YYYY HH24:MI') AS time,CASE WHEN o.state='SENT' AND expires<=clock_timestamp() THEN 'EXPIRED' ELSE o.state END AS state,expires FROM appointment_reassignment_offer o JOIN doctor d ON d.id=o.target WHERE coordination=$1 ORDER BY o.id`,
      [id],
    );
    return { ...c, history, offers };
  }
  // Tìm khung thay thế cho trường hợp cụ thể trước khi quản trị viên lập đề nghị.
  async options(id: number, u: Principal, day: string) {
    const c = await this.get(id, u);
    check(c.state === 'OPEN' && c.status !== 'SENT');
    const data = await this.bookings.dayAvailability(c.patient, day, c.booking);
    return data.doctors
      .filter((d) =>
        suitable(
          c.original,
          c.specialty,
          c.previous.slice(0, 10),
          d.id,
          d.specialty,
          day,
        ),
      )
      .map((d) => ({
        id: d.id,
        name: d.name,
        times: d.slots.filter((x) => x.status === 'free').map((x) => x.time),
      }))
      .filter((d) => d.times.length);
  }
  // Khóa hồ sơ điều phối và kiểm phiên bản khi đổi đề nghị hoặc nhận phản hồi.
  async change(
    id: number,
    u: Principal,
    action:
      | 'NEW_OFFER'
      | 'OFFER_REVOKED'
      | 'REASSIGNED'
      | 'OTHER_REQUEST'
      | 'CLINIC_CANCEL',
    b: Change,
  ) {
    return this.db.transaction(async (m) => {
      await m.query(serial);
      const c = await this.get(id, u, m, true);
      const admin = u.role === 'ADMIN';
      if (
        action !== 'CLINIC_CANCEL' &&
        admin !== ['NEW_OFFER', 'OFFER_REVOKED'].includes(action)
      )
        throw new ForbiddenException();
      check(c.state === 'OPEN' && c.version === b.version);
      const a = await this.bookings.record(c.booking, m, true);
      check(
        a.coordination === id &&
          [0, 1, 4].includes(a.confirmCondition ?? -9) &&
          !a.checkedInAt &&
          !a.startedAt &&
          a.doctorId === c.original &&
          a.apTime.getTime() === Date.parse(c.previous),
      );
      let state = 'OPEN',
        result: string = action,
        notify: number | null = null;
      const close = async (next: string) => {
        const rows = await m.query<unknown[]>(
          `WITH changed AS (UPDATE appointment_reassignment_offer SET state=$2 WHERE id=$1 AND state='SENT' AND expires>clock_timestamp() RETURNING id) SELECT id FROM changed`,
          [c.offer, next],
        );
        check(rows.length);
        result = next;
      };
      if (action === 'NEW_OFFER' || action === 'REASSIGNED') {
        const accept = action === 'REASSIGNED';
        check(accept ? c.status === 'SENT' : c.status !== 'SENT');
        const target = accept ? c.target : b.doctorId,
          slot = accept ? c.slot : b.apTime;
        check(target && slot);
        const time = bookingTime(slot);
        const docs = await m.query<{ id: number; specialty: string }[]>(
          `SELECT id,specialty FROM doctor WHERE id IN ($1,$2) ORDER BY id FOR SHARE`,
          [target, c.original],
        );
        check(
          suitable(
            c.original,
            docs.find((d) => d.id === c.original)?.specialty ?? null,
            c.previous.slice(0, 10),
            target,
            docs.find((d) => d.id === target)?.specialty ?? null,
            time.wall.slice(0, 10),
          ),
        );
        const d = await this.bookings.shift(m, target, time);
        await this.bookings.conflict(
          m,
          c.patient,
          target,
          time,
          c.booking,
          accept ? c.offer : undefined,
        );
        if (accept) {
          await close('ACCEPTED');
          await m.query(
            `UPDATE appointment SET "doctorId"=$2,"doctorName"=$3,"apTime"=$4::timestamp,"confirmCondition"=0,"confirmDate"=NULL,"queueNumber"=NULL,"ticketCode"=NULL,"expectedTime"=NULL WHERE id=$1`,
            [c.booking, target, d.name, time.wall],
          );
          result = state = 'DONE';
          notify = target;
        } else {
          await m.query(
            `INSERT INTO appointment_reassignment_offer(coordination,target,recipient,slot,expires) VALUES($1,$2,$3,$4::timestamp,least($4::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh',clock_timestamp()+$5::int*interval '1 minute'))`,
            [id, target, c.patient, time.wall, this.minutes],
          );
          result = 'SENT';
        }
      } else if (action === 'CLINIC_CANCEL') {
        check(!admin || b.reason?.trim());
        if (c.status === 'SENT') await close('CANCELLED');
        await m.query(
          `UPDATE appointment SET "confirmCondition"=-2,"cancelledAt"=clock_timestamp() WHERE id=$1`,
          [a.id],
        );
        result = state = 'CANCELLED';
      } else if (action === 'OTHER_REQUEST' && c.status === 'EXPIRED') {
        await m.query(
          "UPDATE appointment_reassignment_offer SET state='OTHER' WHERE id=$1",
          [c.offer],
        );
        result = 'OTHER';
      } else await close(action === 'OTHER_REQUEST' ? 'OTHER' : 'REVOKED');
      await m.query(
        'UPDATE appointment_reassignment SET version=version+1,state=$2,updated=clock_timestamp() WHERE id=$1',
        [id, state],
      );
      await audit(
        m,
        u,
        c.leave_id,
        action,
        c.status,
        result,
        id,
        b.reason,
        notify,
      );
      await this.event(m, a, action);
      return { id, state, result };
    });
  }
}
