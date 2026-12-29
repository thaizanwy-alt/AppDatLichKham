import {
  Controller,
  Post,
  Body,
  Get,
  Delete,
  Param,
  Put,
  Patch,
  Query,
  ParseIntPipe,
  GoneException,
  HttpCode,
  Headers,
} from '@nestjs/common';
import {
  BookingDto,
  ChangeBookingDto,
  CancelBookingDto,
  AvailabilityQuery,
  DayAvailabilityQuery,
} from '../booking/booking.dto';
import { BookingService } from '../booking/booking.service';
import { sessionKey } from '../ai/skin-preview';
import { bookingSlots } from '../booking/booking.rules';
import { UpdatePatientDto } from './dto/update-patient.dto';
import { PatientService } from './patient.service';
import { AuthService } from '../auth/auth.service';
import { Access, CurrentUser, Public } from '../auth/access';
import type { Principal } from '../auth/access';
import { LegacyLoginDto, RegisterDto } from '../auth/auth.dto';
@Controller('patient')
export class PatientController {
  constructor(
    private readonly patientService: PatientService,
    private readonly auth: AuthService,
    private readonly bookings: BookingService,
  ) {}
  @Public() @Get('time-slots') getTimeSlots() {
    return bookingSlots();
  }
  @Access('patient') @Get('availability') availability(
    @Query() query: DayAvailabilityQuery,
    @CurrentUser() user: Principal,
  ) {
    return this.bookings.dayAvailability(
      user.patientId!,
      query.date,
      query.excludeAppointmentId,
    );
  }
  @Access('patient') @Get('available-doctors') getAvailableDoctors(
    @Query() query: AvailabilityQuery,
    @CurrentUser() user: Principal,
  ) {
    return this.bookings.available(
      user.patientId!,
      query.dateTime,
      query.excludeAppointmentId,
    );
  }
  // Lấy chủ lịch từ phiên xác thực khi chuyển yêu cầu cho dịch vụ đặt lịch.
  @Access('patient')
  @Post('create-appointment')
  setAppointment(
    @Body() dto: BookingDto,
    @CurrentUser() user: Principal,
    @Headers('authorization') auth?: string,
  ) {
    return this.bookings.create(user.patientId!, dto, sessionKey(auth));
  }
  @Access('admin') @Post('create-patient') createPatient() {
    throw new GoneException('Use patient registration');
  }
  @Public() @Post('register') register(@Body() dto: RegisterDto) {
    return this.auth.register(dto);
  }
  @Public() @HttpCode(200) @Post('login') login(@Body() dto: LegacyLoginDto) {
    return this.auth.login({ login: dto.phone, password: dto.password });
  }
  @Access('patient-profile')
  @Get(':id')
  getPatientProfile(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.patientService.getPatientById(id).then((patient) =>
      user.role === 'DOCTOR'
        ? {
            id: patient.id,
            name: patient.name,
            age: patient.age,
            gender: patient.gender,
            birthDate: patient.birthDate,
          }
        : patient,
    );
  }
  @Access('patient-profile')
  @Patch(':id')
  updatePatient(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: UpdatePatientDto,
  ) {
    return this.patientService.updatePatient(id, dto);
  }
  @Access('patient-appointments')
  @Get(':id/appointments')
  listAppointment(@Param('id', ParseIntPipe) id: number) {
    return this.bookings.list(id);
  }
  @Access('patient-appointment')
  @Delete('delete-appointment/:id')
  deleteAppointment(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.bookings.cancel(id, user.patientId!);
  }
  @Access('patient-appointment')
  @Post('cancel-appointment/:id')
  @HttpCode(200)
  cancelAppointment(
    @Body() dto: CancelBookingDto,
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.bookings.cancel(id, user.patientId!, dto.expectedRevision);
  }
  @Access('patient-appointment')
  @Put('edit-appointment/:id')
  editAppointment(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: ChangeBookingDto,
    @CurrentUser() user: Principal,
  ) {
    return this.bookings.update(id, user.patientId!, dto);
  }
}
