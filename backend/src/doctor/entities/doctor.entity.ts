// Xóa bỏ import { timeStamp } from "console" bị sinh ra do ấn nhầm
import { Column, Entity, OneToMany, PrimaryGeneratedColumn } from 'typeorm';
import { AppointmentEntity } from '../../patient/entities/appointment.entity';
import { ShiftAssignmentEntity } from './shiftAssignment.entity';
// import { ShiftDTO } from "../dto/shift.dto"; // Tạm ẩn nếu không dùng
// import { ShiftEntity } from "./shift.entity";

@Entity('doctor')
export class DoctorEntity {
  // 🌟 THÊM DẤU "!" VÀO TẤT CẢ CÁC BIẾN ĐỂ SỬA LỖI ĐỎ
  @PrimaryGeneratedColumn()
  id!: number;

  @Column()
  name!: string;

  @Column({ nullable: true, type: 'integer' })
  age!: number | null;

  @Column({ name: 'dateOfBirth', type: 'timestamp', nullable: true })
  dateOfBirth!: Date | null;

  @Column({ nullable: true, type: 'varchar' })
  gender!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  phone!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  address!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  email!: string | null;

  // ==========================================
  // 🌟 THÊM 4 CỘT MỚI TẠO TỪ PGADMIN VÀO ĐÂY
  // ==========================================
  @Column({ nullable: true })
  specialty!: string;

  @Column({ nullable: true, type: 'integer', default: 0 })
  experience!: number | null;

  @Column({ type: 'text', nullable: true })
  description!: string;

  @Column({ nullable: true })
  avatar!: string;

  // ==========================================
  // CÁC QUAN HỆ (RELATIONS)
  // ==========================================
  @OneToMany(() => AppointmentEntity, (appointments) => appointments.doctor)
  appointments!: AppointmentEntity[];

  // làm cái của shift
  // @ManyToMany(() => ShiftEntity, (shift) => shift.doctors)
  // @JoinTable()
  // shifts: ShiftEntity[];

  @OneToMany(() => ShiftAssignmentEntity, (sa) => sa.doctor)
  shiftAssignments!: ShiftAssignmentEntity[];
}
