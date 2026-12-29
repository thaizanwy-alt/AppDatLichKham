import {
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  MaxLength,
  Min,
  ValidateIf,
} from 'class-validator';
import { Type } from 'class-transformer';

export class BookingDto {
  @IsOptional() @IsInt() @Min(1) aiAssessmentId?: number;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsInt()
  @Min(1)
  symptomSummaryResultId?: number;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsString()
  @Matches(/^[a-f0-9]{64}$/)
  symptomSummarySourceVersion?: string;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsUUID('4')
  patientImageId?: string;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsUUID('4')
  skinPreviewRef?: string;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsString()
  @Matches(/^[a-zA-Z0-9_-]{20,64}$/)
  skinChatId?: string;
  @ValidateIf((_dto, value) => value !== undefined)
  @IsInt()
  @Min(1)
  skinChatRevision?: number;
  @IsString()
  @Matches(
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?(?:Z|[+-]\d{2}:\d{2})$/,
  )
  apTime!: string;
  @IsInt() @Min(1) doctorId!: number;
  @IsOptional() @IsInt() @Min(1) patientId?: number;
  @IsOptional() @IsString() @MaxLength(255) doctorName?: string;
  @IsOptional() @IsString() @MaxLength(255) address?: string;
  @IsOptional() @IsString() @MaxLength(10000) note?: string;
  @IsOptional() @IsInt() @Min(1) followupRecommendationId?: number;
  @IsOptional()
  @IsString()
  @Matches(/^[a-f0-9]{32}$/)
  followupRequestKey?: string;
}
export class ChangeBookingDto extends BookingDto {
  @IsOptional() @IsInt() @Min(0) expectedRevision?: number;
}
export class CancelBookingDto {
  @IsOptional() @IsInt() @Min(0) expectedRevision?: number;
}
export class AvailabilityQuery {
  @IsString() dateTime!: string;
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  excludeAppointmentId?: number;
}
export class DayAvailabilityQuery {
  @IsString() @Matches(/^\d{4}-\d{2}-\d{2}$/) date!: string;
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  excludeAppointmentId?: number;
}
