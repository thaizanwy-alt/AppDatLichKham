import {
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  MaxLength,
  MinLength,
} from 'class-validator';
import { Transform } from 'class-transformer';
export class CreateConversationDto {
  @IsString() @MinLength(1) @MaxLength(100) title!: string;
}
export class AiMessageDto {
  @IsString() @MinLength(1) @MaxLength(10000) text!: string;
  @IsString() @Matches(/^[a-f0-9]{32}$/) requestKey!: string;
  @IsOptional() @IsUUID() imageId?: string;
}
export class AiRetryDto {
  @IsString() @Matches(/^[a-f0-9]{32}$/) requestKey!: string;
}

const trimText = ({ value }: { value: unknown }) =>
  typeof value === 'string'
    ? value.includes('\0')
      ? false
      : value.trim()
    : value;

export class SymptomSummaryDto {
  @Transform(trimText)
  @IsString()
  @MinLength(1)
  @MaxLength(2000)
  symptoms!: string;

  @Transform(trimText)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  onset?: string | null;

  @Transform(trimText)
  @IsOptional()
  @IsString()
  @MaxLength(2000)
  progression?: string | null;
}
