import { Column, Entity, OneToMany, PrimaryGeneratedColumn } from 'typeorm';
import { AppointmentEntity } from './appointment.entity';

@Entity('patient')
export class PatientEntity {
  @PrimaryGeneratedColumn()
  id!: number;

  @Column()
  name!: string;

  @Column({ nullable: true, type: 'varchar' })
  gender!: string | null;

  @Column({ nullable: true, type: 'integer' })
  age!: number | null;

  @Column({ nullable: true, name: 'birthDate', type: 'timestamp' })
  birthDate!: Date | null;

  @Column({ nullable: true, type: 'varchar' })
  email!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  phone!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  address!: string | null;

  @Column({
    nullable: true,
    name: 'createdAt',
    type: 'timestamp',
    default: () => 'CURRENT_TIMESTAMP',
  })
  createdAt!: Date | null;

  @Column({ nullable: true })
  avatar!: string;

  @Column({ nullable: true, type: 'varchar' })
  cccd!: string | null;

  @Column({ nullable: true, type: 'varchar' })
  bhyt!: string | null;

  @Column({ type: 'boolean', nullable: true })
  hasBhyt!: boolean | null;

  @OneToMany(() => AppointmentEntity, (appointment) => appointment.patient)
  appointments!: AppointmentEntity[];

  // Thêm dòng này vào dưới các cột cũ của Quý
  @Column({ type: 'varchar', length: 255, nullable: true, select: false })
  password!: string;
}
