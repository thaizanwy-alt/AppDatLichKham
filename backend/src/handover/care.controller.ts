import {
  Controller,
  Get,
  Post,
  Body,
  Query,
  Param,
  ParseIntPipe,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import {
  IsIn,
  IsString,
  MaxLength,
  Matches,
  IsOptional,
  IsInt,
  Min,
  Equals,
} from 'class-validator';
import { Access, CurrentUser } from '../auth/access';
import type { Principal } from '../auth/access';
import { DataSource } from 'typeorm';
import { CareService, operations } from './care.service';
import { clinicClock } from '../visits/workflow';
class Update {
  @IsInt() @Min(0) revision!: number;
  @IsOptional() @IsString() @MaxLength(500) reason?: string;
  @IsOptional() @IsString() @MaxLength(500) note?: string;
  @IsOptional() @IsInt() @Min(1) target?: number;
  @IsOptional() @IsString() @MaxLength(10000) observations?: string;
  @IsOptional() @IsString() @MaxLength(10000) instructions?: string;
  @IsOptional() @IsString() @MaxLength(10000) conclusion?: string;
  @IsIn(operations) action!: string;
}
class Emergency {
  @Equals(true) confirmed!: boolean;
  @IsString() @Matches(/\S/) @MaxLength(500) reason!: string;
}
class Read {
  @IsString() @MaxLength(60) key!: string;
}
const inbox = `WITH notices AS (
SELECT 'h'||h.id AS key,h.action,h.created,h.leave_id,c.booking FROM coordination_history h LEFT JOIN appointment_reassignment c ON c.id=h.coordination LEFT JOIN doctor_leave_request l ON l.id=h.leave_id LEFT JOIN "shiftAssignment" s ON s.id=l.assignment WHERE ($1::int IS NULL OR h.notify=$1 OR s."doctorId"=$1 OR c.original=$1)
UNION ALL SELECT 'e'||e.id,e.action,e."createdAt",NULL,e."appointmentId" FROM appointment_event e WHERE (e.action IN ('CANCELLED','RESCHEDULED','UPDATED','PAUSE','RESUME') OR (e.action='CLINIC_CANCEL' AND e.actor IS NOT NULL AND $1 IS NULL) OR e.action LIKE 'HAND_%') AND ($1 IS NULL OR e."doctorId"=$1 OR (e."nextDoctor"=$1 AND e.action IN ('HAND_CONSENT','HAND_ACCEPT','HAND_DECLINE')))
UNION ALL SELECT 'a'||a.id,'BOOKED',a."apTime" AT TIME ZONE 'Asia/Ho_Chi_Minh',NULL,a.id FROM appointment a WHERE ($1 IS NULL OR a."doctorId"=$1) AND a."confirmCondition"=0
UNION ALL SELECT 'x'||o.id,'EXPIRED',o.expires,c.leave_id,c.booking FROM appointment_reassignment_offer o JOIN appointment_reassignment c ON c.id=o.coordination WHERE o.state='SENT' AND o.expires<=clock_timestamp() AND ($1 IS NULL OR c.original=$1)
UNION ALL SELECT 'l'||i.id,'LOCK',i.created,NULL,NULL FROM care_internal i WHERE i.action='LOCK' AND $1 IS NULL
UNION ALL SELECT 't'||a.id,'OVERDUE',a."apTime" AT TIME ZONE 'Asia/Ho_Chi_Minh',NULL,a.id FROM appointment a WHERE a."confirmCondition" IN (0,1,4) AND a.care IS DISTINCT FROM 'CLOSED' AND ($1 IS NULL OR a."doctorId"=$1) AND a."apTime"<($3::timestamptz AT TIME ZONE 'Asia/Ho_Chi_Minh') AND NOT EXISTS(SELECT 1 FROM "shiftAssignment" s WHERE s."doctorId"=a."doctorId" AND s."startTime"<=a."apTime" AND a."apTime"<s."endTime" AND s."endTime">($3::timestamptz AT TIME ZONE 'Asia/Ho_Chi_Minh') AND s.status='ACTIVE')
), scoped AS (SELECT n.*,r.seen FROM notices n LEFT JOIN staff_read r ON r.account=$2 AND r.notice=n.key) `;
@Controller('care')
export class CareController {
  constructor(
    private care: CareService,
    private db: DataSource,
  ) {}
  // Xác định phạm vi hộp thư nhân viên từ vai trò đã xác thực.
  private staff(u: Principal) {
    if (u.role !== 'ADMIN' && (u.role !== 'DOCTOR' || !u.doctorId))
      throw new ForbiddenException();
    return [u.doctorId, u.id, clinicClock.now()];
  }
  @Access('authenticated') @Get('alerts') async alerts(
    @CurrentUser() u: Principal,
    @Query('page') p?: string,
    @Query('unread') unread?: string,
  ) {
    const args = this.staff(u);
    const page = Number(p ?? 1);
    if (!Number.isSafeInteger(page) || page < 1 || page > 100000)
      throw new NotFoundException();
    // BOOKED has a scheduled slot, not a creation timestamp. Interleave newest
    // requests by ID with dated events so neither stream buries the other.
    const [result] = await this.db.query<{ count: number; rows: unknown[] }[]>(
      inbox +
        `SELECT (SELECT count(*)::int FROM scoped WHERE seen IS NULL) AS count,
         coalesce((SELECT json_agg(t) FROM (
           SELECT * FROM scoped WHERE NOT $4::boolean OR seen IS NULL
           ORDER BY row_number() OVER (
             PARTITION BY action='BOOKED'
             ORDER BY CASE WHEN action='BOOKED' THEN booking END DESC, created DESC, key DESC
           ), (action='BOOKED')
           LIMIT 25 OFFSET $5
         ) t),'[]'::json) AS rows`,
      [...args, unread === 'true', (page - 1) * 25],
    );
    return result;
  }
  @Access('authenticated') @Post('read') async read(
    @CurrentUser() u: Principal,
    @Body() b: Read,
  ) {
    const args = this.staff(u);
    await this.db.query(
      inbox +
        `INSERT INTO staff_read(account,notice) SELECT $2,key FROM scoped WHERE (key=$4 OR $4='all') AND seen IS NULL ON CONFLICT DO NOTHING`,
      [...args, b.key],
    );
    return { ok: true };
  }
  @Access('authenticated') @Get() list(@CurrentUser() u: Principal) {
    this.staff(u);
    return this.care.queue(u);
  }
  @Access('admin') @Get('locks/:id') locks(
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.care.locks(id);
  }
  @Access('admin') @Post('locks/:id') emergency(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Emergency,
  ) {
    return this.care.emergency(u, id, b.reason);
  }
  @Access('authenticated') @Get(':id') detail(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.care.queue(u, id);
  }
  @Access('admin') @Get(':id/options') options(
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.care.candidates(id);
  }
  @Access('authenticated') @Post(':id') change(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Update,
  ) {
    return this.care.act(u, id, b.action, b);
  }
}
