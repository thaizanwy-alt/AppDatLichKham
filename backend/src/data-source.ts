import 'reflect-metadata';
import { DataSource } from 'typeorm';
import { getDatabaseConnectionOptions } from './database/database.config';
import { DoctorEntity } from './doctor/entities/doctor.entity';
import { ShiftEntity } from './doctor/entities/shift.entity';
import { ShiftAssignmentEntity } from './doctor/entities/shiftAssignment.entity';
import { AppointmentEntity } from './patient/entities/appointment.entity';
import { PatientEntity } from './patient/entities/patient.entity';
import { AccountEntity } from './auth/account.entity';

// CLI dùng cùng đích với Nest, chỉ tìm chuỗi migration trong baseline khi được yêu cầu.
export const AppDataSource = new DataSource({
  ...getDatabaseConnectionOptions(),
  installExtensions: false,
  logging: false,
  entities: [
    DoctorEntity,
    ShiftEntity,
    ShiftAssignmentEntity,
    AppointmentEntity,
    PatientEntity,
    AccountEntity,
  ],
  migrationsTableName: 'medai_schema_history',
  migrations: [
    __dirname.replaceAll('\\', '/') +
      '/baseline/*.' +
      (__filename.endsWith('.ts') ? 'ts' : 'js'),
  ],
});
