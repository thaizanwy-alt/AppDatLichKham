import {
  IsIn,
  IsInt,
  IsString,
  Length,
  Matches,
  Min,
  ValidateIf,
} from 'class-validator';
import { Transform } from 'class-transformer';

export class LoginDto {
  @IsString() @Length(1, 100) @Matches(/^[a-zA-Z0-9_+@.-]+$/) login!: string;
  @IsString() @Length(1, 128) password!: string;
}
export class LegacyLoginDto {
  @IsString() @Matches(/^\+?[0-9]{8,15}$/) phone!: string;
  @IsString() @Length(1, 128) password!: string;
}
export class RegisterDto {
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.normalize('NFC').trim() : value,
  )
  @IsString()
  @Length(1, 100)
  @Matches(/\S/)
  name!: string;
  @IsString() @Matches(/^\+?[0-9]{8,15}$/) phone!: string;
  @IsString() @Length(12, 128) password!: string;
}
export class ProvisionDto extends LoginDto {
  @IsString()
  @Length(3, 100)
  @Matches(/^[a-zA-Z0-9_+@.-]+$/)
  declare login: string;
  @IsString() @Length(12, 128) declare password: string;
  @IsIn(['DOCTOR', 'ADMIN']) role!: 'DOCTOR' | 'ADMIN';
  @ValidateIf(
    (o: ProvisionDto) => o.role === 'DOCTOR' || o.doctorId !== undefined,
  )
  @IsInt()
  @Min(1)
  doctorId?: number;
}

export class AdminCredentialsDto {
  @IsString() @Length(1, 128) currentPassword!: string;
  @ValidateIf((_dto: unknown, value: unknown) => value !== undefined)
  @IsString()
  @Length(3, 100)
  @Matches(/^[a-zA-Z0-9_+@.-]+$/)
  login?: string;
  @ValidateIf(
    (dto: AdminCredentialsDto) =>
      dto.newPassword !== undefined || dto.confirmPassword !== undefined,
  )
  @IsString()
  @Length(12, 128)
  newPassword?: string;
  @ValidateIf(
    (dto: AdminCredentialsDto) =>
      dto.newPassword !== undefined || dto.confirmPassword !== undefined,
  )
  @IsString()
  @Length(12, 128)
  confirmPassword?: string;
}
