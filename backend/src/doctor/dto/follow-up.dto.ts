import { IsString, Matches, MaxLength } from 'class-validator';
export class FollowUpDto {
  @IsString() @Matches(/^\d{4}-\d{2}-\d{2}$/) date!: string;
  @IsString() @Matches(/^([01]\d|2[0-3]):[0-5]\d$/) time!: string;
  @IsString() @MaxLength(10000) note!: string;
}
