import { DoctorEntity } from '../entities/doctor.entity';
import { AppointmentEntity } from '../../patient/entities/appointment.entity';
import { ShiftAssignmentEntity } from '../entities/shiftAssignment.entity';
import { ShiftDTO } from '../dto/shift.dto';
import { CreateDoctorDto } from '../dto/create-doctor.dto';

export interface IDoctorService {
  createDoctor(dto: CreateDoctorDto): Promise<DoctorEntity>;

  // 🌟 ĐÃ SỬA: Thêm doctorId: number vào 2 hàm này để đồng bộ với Service
  listUnacceptedAppointment(doctorId: number): Promise<AppointmentEntity[]>;
  listAcceptedAppointment(doctorId: number): Promise<AppointmentEntity[]>;

  //shifts
  addWorkingTime(
    doctorId: number,
    shifts: ShiftDTO[],
  ): Promise<ShiftAssignmentEntity[]>;
  deleteShift(doctorId: number, shiftId: number): Promise<void>;
  listOfShifts(doctorId: number): Promise<ShiftAssignmentEntity[]>;

  // cancelAppointment(appointment: Appointment): Promise<void>;
  cancelShift(doctorId: number, shiftId: number): Promise<void>;
  reAppointment(
    appointmentId: number,
    newApTime: Date,
    newConfirmDate: Date,
    newNote: string,
  ): Promise<AppointmentEntity>;
  confirmAppointment(
    appointmentId: number,
    note: string,
    confirmDate: Date,
  ): Promise<AppointmentEntity>;
  calculateTime(): Promise<void>;
}
