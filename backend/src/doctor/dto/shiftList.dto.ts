import { ApiProperty } from '@nestjs/swagger';
import { ShiftDTO } from './shift.dto';
import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  ValidateNested,
} from 'class-validator';

export class ShiftListDTO {
  @ApiProperty({ type: [ShiftDTO] })
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(31)
  @ValidateNested({ each: true })
  @Type(() => ShiftDTO)
  shifts!: ShiftDTO[];
}
