import { DataSource } from 'typeorm';
import { getDatabaseConnectionOptions } from '../database/database.config';
import { PatientEntity } from '../patient/entities/patient.entity';
import { AppointmentEntity } from '../patient/entities/appointment.entity';
import { DoctorEntity } from '../doctor/entities/doctor.entity';
import { ShiftEntity } from '../doctor/entities/shift.entity';
import { ShiftAssignmentEntity } from '../doctor/entities/shiftAssignment.entity';
import { AccountEntity } from './account.entity';
import { CreateAuthAccounts1792886400000 } from './migrations/1792886400000-CreateAuthAccounts';

export function createAuthDataSource() {
  return new DataSource({
    ...getDatabaseConnectionOptions(),
    installExtensions: false,
    logging: false,
    entities: [
      PatientEntity,
      AppointmentEntity,
      DoctorEntity,
      ShiftEntity,
      ShiftAssignmentEntity,
      AccountEntity,
    ],
    migrations: [CreateAuthAccounts1792886400000],
    migrationsTableName: 'auth_migrations',
  });
}
