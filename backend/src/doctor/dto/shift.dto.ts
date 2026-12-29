import { ApiProperty } from '@nestjs/swagger';
import { IsDate, IsInt, IsIn, IsOptional, Min } from 'class-validator';
import { Type } from 'class-transformer';

export class ShiftDTO {
  @ApiProperty()
  @IsOptional()
  @IsInt()
  @Min(1)
  id!: number;

  @ApiProperty()
  @IsInt()
  @Min(1)
  shiftId!: number;

  @ApiProperty()
  @IsOptional()
  @IsInt()
  @Min(1)
  doctorId!: number;

  @ApiProperty()
  @IsIn(['morning', 'afternoon'])
  type!: string;

  @ApiProperty()
  @IsDate()
  @IsOptional()
  @Type(() => Date)
  startTime!: Date;

  @ApiProperty()
  @IsDate()
  @Type(() => Date)
  endTime!: Date;
}
