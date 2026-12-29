import { Injectable, NotFoundException, GoneException } from '@nestjs/common';
import { IDoctorService } from './interfaces/doctor_service.interface';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository, In } from 'typeorm';
import { DoctorEntity } from './entities/doctor.entity';
import { ShiftEntity } from './entities/shift.entity';
import { AppointmentEntity } from '../patient/entities/appointment.entity';
import { ShiftAssignmentEntity } from './entities/shiftAssignment.entity';
import { ShiftDTO } from './dto/shift.dto';
import { CreateDoctorDto } from './dto/create-doctor.dto';

const publicDoctorFields = {
  id: true,
  name: true,
  specialty: true,
  experience: true,
  description: true,
  avatar: true,
} as const;

@Injectable()
export class DoctorService implements IDoctorService {
  constructor(
    @InjectRepository(DoctorEntity)
    private doctorRepo: Repository<DoctorEntity>,

    @InjectRepository(ShiftEntity)
    private shiftRepo: Repository<ShiftEntity>,

    @InjectRepository(AppointmentEntity)
    private appointmentRepo: Repository<AppointmentEntity>,

    @InjectRepository(ShiftAssignmentEntity)
    private shiftAssignmentRepo: Repository<ShiftAssignmentEntity>,
  ) {}

  createDoctor(dto: CreateDoctorDto): Promise<DoctorEntity> {
    return this.doctorRepo.save(this.doctorRepo.create(dto));
  }

  // 🌟 ĐÃ CẬP NHẬT: Đảm bảo TypeORM bốc toàn bộ các cột (bao gồm cả cột chứa link PDF)
  async listUnacceptedAppointment(
    doctorId: number,
  ): Promise<AppointmentEntity[]> {
    return await this.appointmentRepo.find({
      where: {
        confirmCondition: 0,
        doctor: { id: doctorId },
      },
      relations: ['patient'],
      select: {
        patient: {
          id: true,
          name: true,
          age: true,
          gender: true,
          birthDate: true,
        },
      },
    });
  }

  async listAcceptedAppointment(
    doctorId: number,
  ): Promise<AppointmentEntity[]> {
    return await this.appointmentRepo.find({
      where: {
        confirmCondition: In([1, 2, 4]),
        doctor: { id: doctorId },
      },
      relations: ['patient'],
      select: {
        patient: {
          id: true,
          name: true,
          age: true,
          gender: true,
          birthDate: true,
        },
      },
    });
  }

  async listOfShifts(doctorId: number): Promise<ShiftAssignmentEntity[]> {
    const shift = await this.shiftAssignmentRepo.find({
      where: {
        doctor: {
          id: doctorId,
        },
      },
    });
    if (!shift) return [];
    return shift;
  }

  addWorkingTime(
    ...args: [doctorId: number, shifts: ShiftDTO[]]
  ): Promise<ShiftAssignmentEntity[]> {
    void args;
    return Promise.reject(new GoneException('Use doctor/clinic-shifts'));
  }
  deleteShift(...args: [doctorId: number, shiftId: number]): Promise<void> {
    void args;
    return Promise.reject(new GoneException('Use doctor/clinic-shifts'));
  }
  cancelShift(...args: [doctorId: number, shiftId: number]): Promise<void> {
    void args;
    return Promise.reject(new GoneException('Use doctor/clinic-shifts'));
  }
  async reAppointment(
    reAppointmentId: number,
    newApTime: Date,
    newConfirmTime: Date,
    newNote: string,
  ): Promise<AppointmentEntity> {
    await this.appointmentRepo.update(
      { id: reAppointmentId },
      { apTime: newApTime, confirmDate: newConfirmTime, note: newNote },
    );
    const reAppointment = await this.appointmentRepo.findOne({
      where: { id: reAppointmentId },
    });
    if (!reAppointment) return Promise.resolve({} as AppointmentEntity);
    return reAppointment;
  }

  async confirmAppointment(
    appointmentId: number,
    note: string,
    confirmDate: Date,
  ): Promise<AppointmentEntity> {
    await this.appointmentRepo.update(
      { id: appointmentId },
      { note: note, confirmCondition: 1, confirmDate: confirmDate },
    );
    const confirmedAppointment = await this.appointmentRepo.findOne({
      where: { id: appointmentId },
    });
    if (!confirmedAppointment) return Promise.resolve({} as AppointmentEntity);
    return confirmedAppointment;
  }

  async rejectAppointment(appointmentId: number): Promise<AppointmentEntity> {
    await this.appointmentRepo.update(
      { id: appointmentId },
      { confirmCondition: -1 },
    );
    const rejectedAppointment = await this.appointmentRepo.findOne({
      where: { id: appointmentId },
    });
    if (!rejectedAppointment) return Promise.resolve({} as AppointmentEntity);
    return rejectedAppointment;
  }

  async completeAppointment(appointmentId: number): Promise<AppointmentEntity> {
    await this.appointmentRepo.update(
      { id: appointmentId },
      { confirmCondition: 2 },
    );
    const completedAppointment = await this.appointmentRepo.findOne({
      where: { id: appointmentId },
    });
    if (!completedAppointment) return Promise.resolve({} as AppointmentEntity);
    return completedAppointment;
  }

  async missedAppointment(appointmentId: number): Promise<AppointmentEntity> {
    await this.appointmentRepo.update(
      { id: appointmentId },
      { confirmCondition: 3 },
    );
    const missedAppt = await this.appointmentRepo.findOne({
      where: { id: appointmentId },
    });
    if (!missedAppt) return Promise.resolve({} as AppointmentEntity);
    return missedAppt;
  }

  calculateTime(): Promise<void> {
    return Promise.resolve();
  }

  // Cấp danh mục cho màn chọn bác sĩ theo các trường được phép hiển thị.
  async getAllDoctors() {
    return this.doctorRepo
      .createQueryBuilder('doctor')
      .select(Object.keys(publicDoctorFields).map((field) => `doctor.${field}`))
      .where("to_jsonb(doctor)->>'archivedAt' IS NULL")
      .getMany();
  }

  // Trả hồ sơ riêng của bác sĩ qua tuyến đã kiểm chủ thể.
  async getOwnProfile(doctorId: number) {
    const doctor = await this.doctorRepo.findOne({
      where: { id: doctorId },
      select: {
        ...publicDoctorFields,
        dateOfBirth: true,
        gender: true,
        phone: true,
        address: true,
        email: true,
      },
    });
    if (!doctor) throw new NotFoundException('Resource not found');

    // PostgreSQL stores this as a calendar date in a timestamp without timezone.
    const { dateOfBirth, ...profile } = doctor;
    const pad = (value: number) => String(value).padStart(2, '0');
    return {
      ...profile,
      dateOfBirth: dateOfBirth
        ? `${dateOfBirth.getFullYear()}-${pad(dateOfBirth.getMonth() + 1)}-${pad(dateOfBirth.getDate())}`
        : null,
    };
  }

  async scheduleFollowUp(
    id: number,
    date: string,
    time: string,
    note: string,
  ): Promise<AppointmentEntity> {
    const appointment = await this.appointmentRepo.findOne({ where: { id } });
    if (!appointment) {
      throw new NotFoundException('Không tìm thấy lịch hẹn để hẹn tái khám!');
    }
    const combinedDateTime = new Date(`${date}T${time}:00`);
    appointment.confirmCondition = 4;
    appointment.apTime = combinedDateTime;
    appointment.note = note;
    return await this.appointmentRepo.save(appointment);
  }
}
