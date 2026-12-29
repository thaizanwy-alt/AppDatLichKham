import {
  BadRequestException,
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  HttpException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { DataSource } from 'typeorm';
import { AuthService } from './auth.service';
import { POLICY, PUBLIC } from './access';
import type { Policy, Principal } from './access';
import { AppointmentEntity } from '../patient/entities/appointment.entity';

@Injectable()
export class AuthGuard implements CanActivate {
  private readonly attempts = new Map<
    string,
    { count: number; until: number }
  >();
  constructor(
    private readonly reflector: Reflector,
    private readonly auth: AuthService,
    private readonly db: DataSource,
  ) {}
  // Đọc chính sách từ handler và controller. Tuyến thiếu chính sách bị từ chối dù token hợp lệ.
  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context
      .switchToHttp()
      .getRequest<
        import('express').Request<
          Record<string, string>,
          unknown,
          { patientId?: unknown }
        > & { user?: import('./access').Principal }
      >();
    const targets = [context.getHandler(), context.getClass()];
    if (this.reflector.getAllAndOverride<boolean>(PUBLIC, targets)) {
      if (req.method === 'POST') this.limit(req.ip ?? 'local');
      return true;
    }
    const header = req.headers.authorization;
    if (
      typeof header !== 'string' ||
      !/^Bearer [^\s]+$/i.test(header) ||
      header.length > 4096
    )
      throw new UnauthorizedException();
    const user = (req.user = await this.auth.authenticate(header.slice(7)));
    const policy = this.reflector.getAllAndOverride<Policy>(POLICY, targets);
    if (!policy) throw new ForbiddenException(); // New routes fail closed until reviewed.
    if (policy === 'authenticated') return true;
    if (policy === 'admin') return this.role(user, 'ADMIN');
    if (policy === 'patient-avatar') {
      if (user.role === 'PATIENT' && user.patientId === this.id(req.params.id))
        return true;
      throw new NotFoundException('Resource not found');
    }
    if (policy === 'patient') {
      this.role(user, 'PATIENT');
      if (
        req.body?.patientId !== undefined &&
        req.body.patientId !== user.patientId
      )
        throw new NotFoundException('Resource not found');
      return true;
    }
    if (policy === 'patient-profile' || policy === 'patient-appointments') {
      const id = this.id(req.params.id);
      if (user.role === 'PATIENT' && user.patientId === id) return true;
      if (
        policy === 'patient-profile' &&
        req.method === 'GET' &&
        user.role === 'DOCTOR'
      ) {
        const allowed = await this.db
          .getRepository(AppointmentEntity)
          .existsBy({ patientId: id, doctorId: user.doctorId! });
        if (allowed) return true;
      }
      throw new NotFoundException('Resource not found');
    }
    if (policy === 'doctor-self' || policy === 'doctor-shifts') {
      if (user.role === 'ADMIN' && policy === 'doctor-shifts') return true;
      if (
        user.role === 'DOCTOR' &&
        user.doctorId === this.id(req.params.doctorId ?? req.params.id)
      )
        return true;
      throw new NotFoundException('Resource not found');
    }
    const appointment = await this.db
      .getRepository(AppointmentEntity)
      .findOneBy({ id: this.id(req.params.id) });
    const patientAllowed =
      (policy === 'pdf' || policy === 'patient-appointment') &&
      user.role === 'PATIENT' &&
      appointment?.patientId === user.patientId;
    const doctorAllowed =
      (policy === 'pdf' || policy === 'doctor-appointment') &&
      user.role === 'DOCTOR' &&
      appointment?.doctorId === user.doctorId;
    if (!appointment || (!patientAllowed && !doctorAllowed))
      throw new NotFoundException('Resource not found');
    return true;
  }
  private id(value: unknown): number {
    if (
      typeof value !== 'string' ||
      !/^[1-9]\d*$/.test(value) ||
      !Number.isSafeInteger(Number(value))
    )
      throw new BadRequestException('Invalid resource ID');
    return Number(value);
  }
  private role(user: Principal, role: Principal['role']): true {
    if (user.role !== role) throw new ForbiddenException();
    return true;
  }
  // Hạn chế số lần gửi ở các tuyến công khai theo địa chỉ trong tiến trình hiện tại.
  private limit(key: string) {
    const now = Date.now();
    for (const [ip, entry] of this.attempts)
      if (entry.until <= now) this.attempts.delete(ip);
    if (this.attempts.size > 10000 && !this.attempts.has(key))
      throw new HttpException('Too many requests', 429);
    const entry = this.attempts.get(key) ?? { count: 0, until: now + 60000 };
    this.attempts.set(key, entry);
    if (++entry.count > 30) throw new HttpException('Too many requests', 429);
  }
}
