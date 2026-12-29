import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { PatientEntity } from './entities/patient.entity';
import { UpdatePatientDto } from './dto/update-patient.dto';
import {
  birthDay,
  bookingReadiness,
  genderValue,
  normalizedText,
  PROFILE_POLICY,
  profileAge,
  ProfileError,
  profileIssues,
} from './profile.rules';

@Injectable()
export class PatientService {
  constructor(
    @InjectRepository(PatientEntity)
    private readonly patientRepo: Repository<PatientEntity>,
  ) {}
  // Ghi các trường hồ sơ đã nhận theo đúng mã bệnh nhân được kiểm quyền.
  async updatePatient(id: number, dto: UpdatePatientDto) {
    await this.patientRepo.manager.transaction(async (manager) => {
      const patient = await manager.findOne(PatientEntity, {
        where: { id },
        lock: { mode: 'pessimistic_write' },
      });
      if (!patient) throw new NotFoundException('Resource not found');
      // DTO class fields may exist with undefined values. Only supplied values
      // participate in PATCH; omitted fields must never be cleared.
      const patch: Partial<Omit<PatientEntity, 'appointments'>> = {};
      if (dto.hasBhyt !== undefined) patch.hasBhyt = dto.hasBhyt;
      if (dto.name !== undefined) patch.name = normalizedText(dto.name);
      for (const key of ['address', 'cccd', 'bhyt', 'email'] as const)
        if (dto[key] !== undefined)
          patch[key] = normalizedText(dto[key]) || null;
      if (dto.name !== undefined && !patch.name)
        throw new ProfileError([
          {
            field: 'name',
            label: 'Họ và tên',
            message: 'Vui lòng nhập họ và tên.',
          },
        ]);
      if (dto.phone !== undefined)
        patch.phone = normalizedText(dto.phone).replace(/[\s()-]/g, '') || null;
      if (dto.gender !== undefined) patch.gender = genderValue(dto.gender);
      if (dto.gender && !patch.gender)
        throw new ProfileError([
          {
            field: 'gender',
            label: 'Giới tính',
            message: 'Chọn giới tính hợp lệ.',
          },
        ]);
      if (patch.bhyt) patch.bhyt = patch.bhyt.toUpperCase();
      if (dto.hasBhyt !== undefined && dto.hasBhyt !== true) patch.bhyt = null;
      if (dto.birthDate !== undefined) {
        const day = birthDay(dto.birthDate);
        if (dto.birthDate && !day)
          throw new ProfileError([
            {
              field: 'birthDate',
              label: 'Ngày sinh',
              message: 'Ngày sinh không hợp lệ.',
            },
          ]);
        patch.birthDate = day ? new Date(day + 'T00:00:00') : null;
      }
      const merged = { ...patient, ...patch };
      const issues = profileIssues(merged, new Date(), false);
      if (issues.length) throw new ProfileError(issues);
      patch.age = profileAge(merged.birthDate);
      await manager.update(PatientEntity, { id }, patch);
    });
    return this.getPatientById(id);
  }
  async getPatientById(id: number) {
    const patient = await this.patientRepo.findOne({ where: { id } });
    if (!patient) throw new NotFoundException('Resource not found');
    return {
      ...patient,
      birthDate: birthDay(patient.birthDate),
      age: profileAge(patient.birthDate),
      gender: genderValue(patient.gender),
      hasBhyt: patient.hasBhyt ?? null,
      profilePolicy: PROFILE_POLICY,
      bookingReadiness: bookingReadiness(patient),
    };
  }
}
