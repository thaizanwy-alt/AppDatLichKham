import { VisitService } from '../visits/visit.service';
import {
  VisitActionDto,
  RejectVisitDto,
  CancelVisitDto,
  EncounterDto,
} from '../visits/visit.dto';
import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Put,
  ParseIntPipe,
} from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { DoctorService } from './doctor.service';
import { CancelShiftDto } from './dto/cancelShift.dto';
import { AppointmentEntity } from 'src/patient/entities/appointment.entity';
import { ReAppointmentDTO } from './dto/RA.dto';
import { ShiftListDTO } from './dto/shiftList.dto';
import { Access, Public, CurrentUser } from '../auth/access';
import { AdminCreateDoctorDto, AdminUpdateDoctorDto } from '../admin/admin.dto';
import { AdminService } from '../admin/admin.service';
import { FollowUpDto } from './dto/follow-up.dto';
import type { Principal } from '../auth/access';
import { BookingService } from '../booking/booking.service';

@Controller('doctor')
@ApiTags('doctor')
export class DoctorController {
  constructor(
    private readonly doctorService: DoctorService,
    private readonly bookings: BookingService,
    private readonly visits: VisitService,
    private readonly admin: AdminService,
  ) {}
  @Access('authenticated') @Get('pending-count') pendingCount(
    @CurrentUser() user: Principal,
  ) {
    return this.visits.pendingCount(user);
  }

  @Access('doctor-self')
  @Get('/list-appointments/:doctorId')
  listAllAppointments(@Param('doctorId', ParseIntPipe) doctorId: number) {
    return this.bookings.doctorList(doctorId);
  }

  @Access('doctor-self')
  @Get('/profile/:doctorId')
  profile(@Param('doctorId', ParseIntPipe) doctorId: number) {
    return this.doctorService.getOwnProfile(doctorId);
  }

  @Access('admin')
  @Patch('/profile/:doctorId')
  updateProfile(
    @Param('doctorId', ParseIntPipe) id: number,
    @Body() dto: AdminUpdateDoctorDto,
  ) {
    return this.admin.updateDoctor(id, dto);
  }

  @Access('admin')
  @Put('/profile/:doctorId')
  replaceProfile(
    @Param('doctorId', ParseIntPipe) id: number,
    @Body() dto: AdminUpdateDoctorDto,
  ) {
    return this.admin.updateDoctor(id, dto);
  }

  @Access('admin')
  @Post('/create-doctor')
  createDoctor(@Body() dto: AdminCreateDoctorDto) {
    return this.admin.createDoctor(dto);
  }

  @Public()
  @Get('/:doctorId/credentials')
  publicCredentials(@Param('doctorId', ParseIntPipe) doctorId: number) {
    return this.admin.publicCredentials(doctorId);
  }

  @Access('doctor-self')
  @Get('/list-unAcpappointment/:doctorId')
  listUnaccpetAppointment(
    @Param('doctorId', ParseIntPipe) doctorId: number,
  ): Promise<AppointmentEntity[]> {
    return this.doctorService.listUnacceptedAppointment(doctorId);
  }

  @Access('doctor-self')
  @Get('/list-appointment/:doctorId')
  listAcceptAppointment(
    @Param('doctorId', ParseIntPipe) doctorId: number,
  ): Promise<AppointmentEntity[]> {
    return this.doctorService.listAcceptedAppointment(doctorId);
  }

  @Access('admin')
  @Post('/addShift/:id')
  addWorkingTime(
    @Param('id', ParseIntPipe) doctorId: number,
    @Body() body: ShiftListDTO,
  ) {
    return this.doctorService.addWorkingTime(doctorId, body.shifts);
  }

  @Access('admin')
  @Post('/cancel-shift')
  cancelShift(@Body() body: CancelShiftDto): Promise<void> {
    return this.doctorService.cancelShift(body.doctorId, body.shiftId);
  }

  @Access('doctor-appointment')
  @Post('/reAppointment/:id')
  reAppointment(
    @Param('id', ParseIntPipe) reAppointmentId: number,
    @Body() reAppointmentDto: ReAppointmentDTO,
    @CurrentUser() user: Principal,
  ): Promise<AppointmentEntity> {
    const { newApTime, newConfirmTime, newNote } = reAppointmentDto;
    return this.bookings.doctorUpdate(reAppointmentId, user.doctorId!, {
      apTime: newApTime,
      confirmDate: newConfirmTime,
      note: newNote,
    });
  }

  @Access('doctor-appointment')
  @Post('/confirm-appointment/:id')
  confirmAppointment(
    @Param('id', ParseIntPipe) appointmentId: number,
    @Body() confirmDto: VisitActionDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits
      .action(appointmentId, user, 'CONFIRMED', confirmDto)
      .then((v) => v.appointment);
  }

  @Access('admin')
  @Delete('/delete-shift/:doctorId/shifts/:shiftId')
  deleteShift(
    @Param('doctorId', ParseIntPipe) doctorId: number,
    @Param('shiftId', ParseIntPipe) shiftId: number,
  ) {
    return this.doctorService.deleteShift(doctorId, shiftId);
  }

  @Access('doctor-shifts')
  @Get('/list-shift/:id')
  listOfShift(@Param('id', ParseIntPipe) doctorId: number) {
    return this.doctorService.listOfShifts(doctorId);
  }

  @Public()
  @Get('/list')
  getAllDoctors() {
    return this.doctorService.getAllDoctors();
  }

  @Access('doctor-appointment')
  @Post('/reject-appointment/:id')
  rejectAppointment(
    @Body() rejectDto: RejectVisitDto,
    @Param('id', ParseIntPipe) appointmentId: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits
      .action(appointmentId, user, 'REJECTED', rejectDto)
      .then((v) => v.appointment);
  }

  @Access('doctor-appointment')
  @Post('/cancel-appointment/:id')
  cancelAppointment(
    @Body() cancelDto: CancelVisitDto,
    @Param('id', ParseIntPipe) appointmentId: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits
      .action(appointmentId, user, 'CLINIC_CANCEL', cancelDto)
      .then((v) => v.appointment);
  }

  @Access('doctor-appointment')
  @Post('/complete-appointment/:id')
  completeAppointment(
    @Body() encounterDto: EncounterDto,
    @Param('id', ParseIntPipe) appointmentId: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits
      .action(appointmentId, user, 'RESULT_AVAILABLE', encounterDto)
      .then((v) => v.appointment);
  }

  @Access('doctor-appointment')
  @Post('/missed-appointment/:id')
  missedAppointment(
    @Param('id', ParseIntPipe) appointmentId: number,
    @CurrentUser() user: Principal,
  ): Promise<AppointmentEntity> {
    return this.bookings.doctorUpdate(appointmentId, user.doctorId!, {
      confirmCondition: 3,
    });
  }

  @Access('doctor-appointment')
  @Post('/follow-up-appointment/:id')
  scheduleFollowUp(
    @Param('id', ParseIntPipe) appointmentId: number,
    @Body() body: FollowUpDto,
    @CurrentUser() user: Principal,
  ): Promise<AppointmentEntity> {
    return this.bookings.doctorUpdate(appointmentId, user.doctorId!, {
      confirmCondition: 4,
      apTime: `${body.date} ${body.time}:00`,
      note: body.note,
    });
  }
}
