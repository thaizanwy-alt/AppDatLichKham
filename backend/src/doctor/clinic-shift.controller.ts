import {
  Body,
  Controller,
  Get,
  Post,
  Delete,
  Param,
  ParseIntPipe,
} from '@nestjs/common';
import { IsIn, IsString, Matches } from 'class-validator';
import { Access, CurrentUser } from '../auth/access';
import type { Principal } from '../auth/access';
import { ClinicShiftService } from './clinic-shift.service';
class RegisterShiftDto {
  @IsString() @Matches(/^\d{4}-\d{2}-\d{2}$/) date!: string;
  @IsIn(['morning', 'afternoon', 'all']) period!: string;
}
@Controller('doctor/clinic-shifts')
export class ClinicShiftController {
  constructor(private readonly shifts: ClinicShiftService) {}
  @Access('authenticated') @Get() list(@CurrentUser() u: Principal) {
    return this.shifts.list(u);
  }
  @Access('authenticated') @Post() save(
    @CurrentUser() u: Principal,
    @Body() d: RegisterShiftDto,
  ) {
    return this.shifts.save(u, d.date, d.period);
  }
  @Access('authenticated') @Delete(':id') cancel(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.shifts.cancel(u, id);
  }
}
