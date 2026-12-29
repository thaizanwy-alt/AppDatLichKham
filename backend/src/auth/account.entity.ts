import {
  Column,
  Entity,
  JoinColumn,
  ManyToOne,
  PrimaryGeneratedColumn,
} from 'typeorm';
import { PatientEntity } from '../patient/entities/patient.entity';
import { DoctorEntity } from '../doctor/entities/doctor.entity';

export type Role = 'PATIENT' | 'DOCTOR' | 'ADMIN';

@Entity('auth_account')
export class AccountEntity {
  @PrimaryGeneratedColumn('uuid') id!: string;
  @Column({ length: 100, unique: true }) login!: string;
  @Column({ length: 255, select: false }) passwordHash!: string;
  @Column({ type: 'varchar', length: 10 }) role!: Role;
  @Column({ default: true }) active!: boolean;
  @Column({ type: 'integer', nullable: true, unique: true }) patientId!:
    | number
    | null;
  @Column({ type: 'integer', nullable: true, unique: true }) doctorId!:
    | number
    | null;
  @ManyToOne(() => PatientEntity, { onDelete: 'RESTRICT' })
  @JoinColumn({ name: 'patientId' })
  patient!: PatientEntity | null;
  @ManyToOne(() => DoctorEntity, { onDelete: 'RESTRICT' })
  @JoinColumn({ name: 'doctorId' })
  doctor!: DoctorEntity | null;
}
