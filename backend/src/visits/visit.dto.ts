import {
  IsInt,
  Min,
  Max,
  IsString,
  MaxLength,
  IsOptional,
  IsIn,
} from 'class-validator';
import { Type } from 'class-transformer';
export class NotificationQueryDto {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(2147483647)
  beforeId?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100) limit?: number;
  @IsOptional() @IsIn(['true', 'false']) unread?: 'true' | 'false';
}
export class VisitActionDto {
  @IsInt() @Min(0) expectedRevision!: number;
}
export class RejectVisitDto extends VisitActionDto {
  @IsString() @MaxLength(2000) reason!: string;
}
export class CancelVisitDto extends VisitActionDto {
  @IsString() @MaxLength(2000) reason!: string;
}
export class EncounterDto extends VisitActionDto {
  @IsString() @MaxLength(10000) observations!: string;
  @IsString() @MaxLength(10000) conclusion!: string;
  @IsString() @MaxLength(10000) instructions!: string;
}

export class CorrectionDto extends EncounterDto {
  @IsInt() @Min(1) version!: number;
  @IsString() @MaxLength(1000) reason!: string;
  @IsOptional() @IsString() @MaxLength(1000) explanation?: string;
}
