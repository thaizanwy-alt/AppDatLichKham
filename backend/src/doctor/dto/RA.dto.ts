import { ApiProperty } from '@nestjs/swagger';
import { IsDate, IsString, MaxLength } from 'class-validator';
import { Type } from 'class-transformer';

export class ReAppointmentDTO {
  @ApiProperty()
  @IsDate()
  @Type(() => Date)
  newApTime!: Date;

  @ApiProperty()
  @IsDate()
  @Type(() => Date)
  newConfirmTime!: Date;

  @ApiProperty()
  @IsString()
  @MaxLength(10000)
  newNote!: string;
}
