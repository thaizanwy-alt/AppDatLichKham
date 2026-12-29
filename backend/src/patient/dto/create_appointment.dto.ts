import { ApiProperty } from '@nestjs/swagger';
import {
  IsString,
  IsDate,
  IsInt,
  IsOptional,
  MaxLength,
  Min,
} from 'class-validator';
import { Type } from 'class-transformer';

export class CreateAppoinmentDTO {
  @ApiProperty()
  @Type(() => Date)
  @IsDate()
  apTime!: Date;

  @ApiProperty()
  @IsString()
  @IsOptional()
  @MaxLength(255)
  address!: string;

  @IsOptional() @IsInt() @Min(1) patientId?: number;
  @IsInt() @Min(1) doctorId!: number;
  @IsOptional() @IsString() @MaxLength(255) doctorName?: string;
  @IsOptional() @IsString() @MaxLength(10000) note?: string;
}
