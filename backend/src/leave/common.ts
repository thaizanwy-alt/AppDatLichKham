import { ConflictException, ForbiddenException } from '@nestjs/common';
import type { EntityManager } from 'typeorm';
import type { Principal } from '../auth/access';
export const serial = 'SELECT pg_advisory_xact_lock(17928866,1)';
export function doctor(u: Principal) {
  if (u.role !== 'DOCTOR' || !u.doctorId) throw new ForbiddenException();
  return u.doctorId;
}
export function check(ok: unknown): asserts ok {
  if (!ok)
    throw new ConflictException(
      'Dữ liệu đã thay đổi hoặc thao tác không còn hợp lệ. Hãy tải lại.',
    );
}
export async function audit(
  m: EntityManager,
  u: Principal,
  id: number | null,
  action: string,
  prior: string | null,
  result: string,
  coordination: number | null = null,
  detail: string | null = null,
  notify: number | null = null,
) {
  await m.query(
    `INSERT INTO coordination_history(leave_id,actor,action,prior,result,coordination,detail,notify) VALUES($1,$2,$3,$4,$5,$6,$7,$8)`,
    [id, u.id, action, prior, result, coordination, detail, notify],
  );
}
