import { IsString, Matches, MaxLength, IsInt, Min } from 'class-validator';
export class FollowupProposalDto {
  @IsString() @Matches(/^\d{4}-\d{2}-\d{2}$/) fromDate!: string;
  @IsString() @Matches(/^\d{4}-\d{2}-\d{2}$/) toDate!: string;
  @IsString() @MaxLength(4000) advice!: string;
}
export class EditFollowupDto extends FollowupProposalDto {
  @IsInt() @Min(0) expectedRevision!: number;
}
