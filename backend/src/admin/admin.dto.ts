import { OmitType, PartialType } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsISO8601,
  IsOptional,
  IsString,
  Length,
  Matches,
  MaxLength,
  Min,
} from 'class-validator';
import { CreateDoctorDto } from '../doctor/dto/create-doctor.dto';

export class AdminDoctorProfileDto extends OmitType(CreateDoctorDto, [
  'dateOfBirth',
] as const) {
  @IsOptional()
  @IsISO8601({ strict: true })
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  dateOfBirth?: string;
}

export class AdminCreateDoctorDto extends AdminDoctorProfileDto {
  @IsString() @Length(3, 100) @Matches(/^[a-zA-Z0-9_+@.-]+$/) login!: string;
  @IsString() @Length(12, 128) password!: string;
}

export class AdminUpdateDoctorDto extends PartialType(AdminDoctorProfileDto) {}

export class DoctorActiveDto {
  @IsBoolean() active!: boolean;
}

export class DoctorCredentialDto {
  @IsIn(['DEGREE', 'CERTIFICATE']) kind!: 'DEGREE' | 'CERTIFICATE';
  @IsString() @Length(1, 200) @Matches(/\S/) title!: string;
  @IsOptional() @IsString() @Length(1, 200) issuer?: string;
  @IsOptional()
  @IsISO8601({ strict: true })
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  issuedOn?: string;
  @IsBoolean() isPublic!: boolean;
}

export class AdminDayQuery {
  @IsOptional()
  @IsISO8601({ strict: true })
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  date?: string;
}

export class AdminAppointmentsQuery extends AdminDayQuery {
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) doctorId?: number;
  @IsOptional()
  @Type(() => Number)
  @IsIn([-2, -1, 0, 1, 2, 3, 4, 5, 6, 7])
  status?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) offset?: number;
}

export class AdminPatientsQuery {
  @IsOptional() @IsString() @MaxLength(100) q?: string;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) offset?: number;
}
