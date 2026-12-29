import {
  IsBoolean,
  IsEmail,
  IsOptional,
  IsString,
  MaxLength,
} from 'class-validator';
export class UpdatePatientDto {
  // Text limits are checked after NFC normalization by profileIssues.
  @IsOptional() @IsString() name?: string;
  @IsOptional() @IsString() @MaxLength(30) gender?: string | null;
  @IsOptional() @IsString() @MaxLength(40) birthDate?: string | null;
  @IsOptional() @IsEmail() @MaxLength(255) email?: string | null;
  @IsOptional() @IsString() @MaxLength(30) phone?: string | null;
  @IsOptional() @IsString() address?: string | null;
  @IsOptional() @IsString() @MaxLength(30) cccd?: string | null;
  @IsOptional() @IsString() @MaxLength(30) bhyt?: string | null;
  @IsOptional() @IsBoolean() hasBhyt?: boolean | null;
}
