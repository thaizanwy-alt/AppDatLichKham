import { Column, Entity, ManyToOne, PrimaryGeneratedColumn } from 'typeorm';
import { DoctorEntity } from './doctor.entity';
import { ShiftEntity } from './shift.entity';

@Entity('shiftAssignment')
export class ShiftAssignmentEntity {
  @Column({ default: false })
  clinicManaged!: boolean;
  @PrimaryGeneratedColumn()
  id!: number;

  @ManyToOne(() => DoctorEntity, (doctor) => doctor.shiftAssignments)
  doctor!: DoctorEntity;

  @ManyToOne(() => ShiftEntity, (shift) => shift.shiftAssignments)
  shift!: ShiftEntity;

  @Column({ nullable: true, type: 'varchar' })
  type!: string | null;

  @Column({ nullable: true, type: 'timestamp' })
  startTime!: Date | null;

  @Column({ nullable: true, type: 'timestamp' })
  endTime!: Date | null;

  @Column({ nullable: true, type: 'varchar' })
  status!: 'ACTIVE' | 'CANCELED' | 'REPLACED' | null;

  // PostgreSQL numeric is returned as a string by pg to preserve precision.
  @Column({ type: 'numeric', precision: 4, scale: 2, nullable: true })
  duration!: string | null;
}
