import {
  createParamDecorator,
  ExecutionContext,
  SetMetadata,
} from '@nestjs/common';
import type { Role } from './account.entity';

export interface Principal {
  id: string;
  role: Role;
  patientId: number | null;
  doctorId: number | null;
}
export type Policy =
  | 'authenticated'
  | 'admin'
  | 'patient'
  | 'patient-avatar'
  | 'patient-profile'
  | 'patient-appointments'
  | 'patient-appointment'
  | 'doctor-self'
  | 'doctor-shifts'
  | 'doctor-appointment'
  | 'pdf';
export const PUBLIC = 'healthcare:public';
export const POLICY = 'healthcare:policy';
export const Public = () => SetMetadata(PUBLIC, true);
export const Access = (policy: Policy) => SetMetadata(POLICY, policy);
export const CurrentUser = createParamDecorator(
  (_: unknown, context: ExecutionContext): Principal =>
    context.switchToHttp().getRequest<{ user: Principal }>().user,
);
