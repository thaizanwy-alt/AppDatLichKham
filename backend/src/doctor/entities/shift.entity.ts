import { Column, Entity, OneToMany, PrimaryGeneratedColumn } from 'typeorm';
// import { DoctorEntity } from "./doctor.entity"; // Tạm ẩn do relation dưới đang comment
import { ShiftAssignmentEntity } from './shiftAssignment.entity';

@Entity('shift')
export class ShiftEntity {
  @PrimaryGeneratedColumn()
  id!: number;

  @Column()
  type!: 'morning' | 'afternoon';

  @Column({ nullable: true, type: 'timestamp' })
  startTime!: Date | null;

  @Column({ nullable: true, type: 'timestamp' })
  endTime!: Date | null;

  // @Column()
  // emergency!: number;

  // @ManyToMany(() => DoctorEntity, (doctor) => doctor.shifts)
  // doctors!: DoctorEntity[];

  @OneToMany(() => ShiftAssignmentEntity, (sa) => sa.shift)
  shiftAssignments!: ShiftAssignmentEntity[];
}
