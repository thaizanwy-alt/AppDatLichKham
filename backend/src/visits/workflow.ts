import { VisitError } from './visit.rules';

// Đọc số phút cấu hình và quy về mili giây để dùng chung cho mọi mốc chuyển trạng thái.
export function policy(env: NodeJS.ProcessEnv = process.env) {
  function minutes(key: string, fallback: number) {
    const raw = env[key] ?? String(fallback);
    if (!/^\d+$/.test(raw) || Number(raw) > 1440) throw Error('Invalid ' + key);
    return Number(raw) * 60000;
  }
  return {
    early: minutes('CHECK_IN_EARLY_MINUTES', 30),
    grace: minutes('NO_SHOW_GRACE_MINUTES', 15),
    cancel: minutes('PATIENT_CANCEL_CUTOFF_MINUTES', 60),
    move: minutes('PATIENT_RESCHEDULE_CUTOFF_MINUTES', 60),
  };
}

export const clinicClock = { now: () => new Date() };
export const phaseSql = `CASE WHEN a.care='CLOSED' THEN 7 WHEN a."confirmCondition" IN (1,4) AND a."startedAt" IS NOT NULL THEN 6 WHEN a."confirmCondition" IN (1,4) AND a."checkedInAt" IS NOT NULL THEN 5 ELSE a."confirmCondition" END`;
export type Timing = {
  confirmCondition: number | null;
  apTime: Date;
  checkedInAt?: Date | null;
  startedAt?: Date | null;
  shiftEnd?: Date | null;
  care?: string | null;
  coordination?: number | null;
  hasEncounter?: boolean;
};
const vnDay = (ms: number) => Math.floor((ms + 7 * 3600000) / 86400000);
// Lịch đã duyệt cần còn hơn 60 phút theo mặc định để đổi hoặc hủy. Ghi vắng tính cả đúng phút thứ 15.
export function permissions(
  a: Timing,
  now = clinicClock.now(),
  rules = policy(),
) {
  const at = a.apTime.getTime(),
    ms = now.getTime(),
    sameDay = vnDay(ms) === vnDay(at);
  const confirmed =
    !a.care &&
    !a.coordination &&
    (a.confirmCondition === 1 || a.confirmCondition === 4);
  const waiting = confirmed && !a.checkedInAt && !a.startedAt;
  const editable =
    !a.coordination && !a.hasEncounter && (a.confirmCondition === 0 || waiting);
  const active = sameDay && !!a.shiftEnd && ms < a.shiftEnd.getTime();
  const canStart = confirmed && !!a.checkedInAt && !a.startedAt && ms >= at;
  const canWrite = confirmed && !!a.checkedInAt && !!a.startedAt && ms >= at;
  return {
    canCancel: editable && at - ms > (confirmed ? rules.cancel : 0),
    canReschedule: editable && at - ms > (confirmed ? rules.move : 0),
    canDoctorCancel: waiting && !a.hasEncounter,
    canCheckIn: waiting && active && ms >= at - rules.early,
    canStart,
    canMiss: waiting && sameDay && !a.hasEncounter && ms >= at + rules.grace,
    canWrite,
    checkInFrom: new Date(at - rules.early),
    missFrom: new Date(at + rules.grace),
    shiftOpen: active,
    sameDay,
    serverNow: now,
  };
}
export type Action =
  | 'CONFIRMED'
  | 'REJECTED'
  | 'CLINIC_CANCEL'
  | 'CHECKED_IN'
  | 'STARTED'
  | 'MISSED'
  | 'DRAFT'
  | 'RESULT_AVAILABLE';
// Kiểm quyền theo thời điểm máy chủ khi ghi để bác sĩ không dùng được trạng thái cũ.
export function transition(a: Timing, action: Action, now: Date) {
  const p = permissions(a, now);
  if (action === 'CONFIRMED' || action === 'REJECTED') {
    if (a.confirmCondition !== 0) throw new VisitError('INVALID_VISIT_STATE');
    return action === 'CONFIRMED' ? 1 : -1;
  }
  if (action === 'CLINIC_CANCEL') {
    if (!p.canDoctorCancel) throw new VisitError('INVALID_VISIT_STATE');
    return -2;
  }
  if (
    action === 'CHECKED_IN'
      ? !p.canCheckIn
      : action === 'STARTED'
        ? !p.canStart
        : action === 'MISSED'
          ? !p.canMiss
          : !p.canWrite
  )
    throw new VisitError('VISIT_NOT_READY');
  return action === 'MISSED'
    ? 3
    : action === 'RESULT_AVAILABLE'
      ? 2
      : a.confirmCondition;
}
