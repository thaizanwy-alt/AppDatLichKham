import { ApiProperty } from '@nestjs/swagger';
import { IsInt, Min } from 'class-validator';

export class CancelShiftDto {
  @ApiProperty()
  @IsInt()
  @Min(1)
  doctorId!: number;

  @ApiProperty()
  @IsInt()
  @Min(1)
  shiftId!: number;
}
