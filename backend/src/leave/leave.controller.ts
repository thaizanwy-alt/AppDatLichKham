import {
  Controller,
  Get,
  Post,
  Param,
  ParseIntPipe,
  Body,
  Query,
} from '@nestjs/common';
import {
  IsString,
  IsIn,
  IsInt,
  Min,
  Max,
  IsOptional,
  Matches,
  MaxLength,
} from 'class-validator';
import { Type } from 'class-transformer';
import { Access, CurrentUser } from '../auth/access';
import type { Principal } from '../auth/access';
import { LeaveService } from './leave.service';
import { ReassignmentService } from './reassignment.service';
class Reason {
  @IsString() @Matches(/\S/) @MaxLength(500) reason!: string;
}
class Submit extends Reason {
  @IsInt() @Min(1) assignment!: number;
  @IsIn(['NORMAL', 'URGENT']) kind!: string;
  @IsOptional() @IsString() @MaxLength(500) note?: string;
}
class Filters {
  @IsOptional() @IsString() @MaxLength(80) search?: string;
  @IsOptional() @Matches(/^\d{4}-\d{2}-\d{2}$/) day?: string;
  @IsOptional() @IsIn(['NORMAL', 'URGENT']) kind?: string;
  @IsOptional()
  @IsIn(['PENDING', 'APPROVED', 'WITHDRAWN', 'REJECTED'])
  state?: string;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100000) page?: number;
}
class Revision {
  @IsInt() @Min(0) version!: number;
}
class Offer extends Revision {
  @IsInt() @Min(1) doctorId!: number;
  @IsString() @MaxLength(40) apTime!: string;
}
class Cancel extends Revision {
  @IsString() @Matches(/\S/) @MaxLength(500) reason!: string;
}
@Controller()
export class LeaveController {
  constructor(
    private l: LeaveService,
    private r: ReassignmentService,
  ) {}
  @Access('authenticated') @Get('leave/alerts') alerts(
    @CurrentUser() u: Principal,
  ) {
    return this.l.alerts(u);
  }
  @Access('authenticated') @Get('leave/shifts') shifts(
    @CurrentUser() u: Principal,
  ) {
    return this.l.shifts(u);
  }
  @Access('authenticated') @Post('leave') submit(
    @CurrentUser() u: Principal,
    @Body() b: Submit,
  ) {
    return this.l.submit(u, b);
  }
  @Access('authenticated') @Get('leave') list(
    @CurrentUser() u: Principal,
    @Query() q: Filters,
  ) {
    return this.l.list(u, q);
  }
  @Access('authenticated') @Get('leave/:id') detail(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.l.list(u, {}, id);
  }
  @Access('authenticated') @Post('leave/:id/withdraw') withdraw(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.l.decide(u, id, 'WITHDRAWN');
  }
  @Access('admin') @Post('leave/:id/approve') approve(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.l.decide(u, id, 'APPROVED');
  }
  @Access('admin') @Post('leave/:id/reject') reject(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Reason,
  ) {
    return this.l.decide(u, id, 'REJECTED', b.reason);
  }
  @Access('admin') @Get('coordination') cases(
    @Query('leave', new ParseIntPipe({ optional: true })) leave?: number,
  ) {
    return this.r.list(leave);
  }
  @Access('authenticated') @Get('coordination/:id') detailCase(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.r.detail(id, u);
  }
  @Access('admin') @Get('coordination/:id/options') options(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Query('day') day: string,
  ) {
    return this.r.options(id, u, day);
  }
  @Access('admin') @Post('coordination/:id/offer') offer(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Offer,
  ) {
    return this.r.change(id, u, 'NEW_OFFER', b);
  }
  @Access('admin') @Post('coordination/:id/revoke') revoke(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Revision,
  ) {
    return this.r.change(id, u, 'OFFER_REVOKED', b);
  }
  @Access('admin') @Post('coordination/:id/cancel') cancel(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Cancel,
  ) {
    return this.r.change(id, u, 'CLINIC_CANCEL', b);
  }
  @Access('patient') @Post('coordination/:id/accept') accept(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Revision,
  ) {
    return this.r.change(id, u, 'REASSIGNED', b);
  }
  @Access('patient') @Post('coordination/:id/other') other(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Revision,
  ) {
    return this.r.change(id, u, 'OTHER_REQUEST', b);
  }
  @Access('patient') @Post('coordination/:id/decline') decline(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() b: Revision,
  ) {
    return this.r.change(id, u, 'CLINIC_CANCEL', b);
  }
}
