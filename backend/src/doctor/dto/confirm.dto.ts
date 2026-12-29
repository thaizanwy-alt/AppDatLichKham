import { ApiProperty } from '@nestjs/swagger';
import { IsDate, IsString, MaxLength } from 'class-validator';
import { Type } from 'class-transformer';

export class ConfirmAppointmentDTO {
  @ApiProperty()
  @IsString()
  @MaxLength(10000)
  note!: string;

  @ApiProperty()
  @IsDate()
  @Type(() => Date)
  confirmDate!: Date;
}
