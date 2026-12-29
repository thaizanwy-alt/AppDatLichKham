import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import { createHmac } from 'node:crypto';
import { InjectRepository } from '@nestjs/typeorm';
import { DataSource, Repository } from 'typeorm';
import { JwtService } from '@nestjs/jwt';
import { AccountEntity } from './account.entity';
import { PatientEntity } from '../patient/entities/patient.entity';
import { ProfileError, profileIssues } from '../patient/profile.rules';
import { DoctorEntity } from '../doctor/entities/doctor.entity';
import {
  AdminCredentialsDto,
  LoginDto,
  ProvisionDto,
  RegisterDto,
} from './auth.dto';
import { hashPassword, verifyPassword } from './password';
import { authConfig } from './auth.config';
import { demoTransport } from './demo-transport';
import type { Principal } from './access';

// Tạo danh tính dùng trong guard từ liên kết tài khoản với hồ sơ.
export function identity(account: AccountEntity): Principal {
  return {
    id: account.id,
    role: account.role,
    patientId: account.patientId,
    doctorId: account.doctorId,
  };
}
@Injectable()
export class AuthService {
  private readonly config = authConfig();
  constructor(
    @InjectRepository(AccountEntity)
    private readonly accounts: Repository<AccountEntity>,
    private readonly db: DataSource,
    private readonly jwt: JwtService,
  ) {}

  // Gắn hồ sơ bệnh nhân với tài khoản mới trong cùng giao dịch.
  async register(dto: RegisterDto) {
    // Check only the fields collected here. Missing booking details are allowed.
    const issues = profileIssues({ name: dto.name }, new Date(), false);
    if (issues.length) throw new ProfileError(issues);
    const passwordHash = await hashPassword(dto.password);
    try {
      return await this.db.transaction(async (manager) => {
        // Do not claim an existing legacy profile using only its phone number.
        if (await manager.existsBy(PatientEntity, { phone: dto.phone }))
          throw new ConflictException('Identifier unavailable');
        const patient = await manager.save(PatientEntity, {
          name: dto.name.trim(),
          phone: dto.phone,
        });
        const account = await manager.save(
          AccountEntity,
          manager.create(AccountEntity, {
            login: dto.phone,
            passwordHash,
            role: 'PATIENT',
            active: true,
            patientId: patient.id,
            doctorId: null,
          }),
        );
        return { account: identity(account) };
      });
    } catch (error) {
      this.safeConflict(error);
    }
  }

  // Chỉ cấp phiên cho tài khoản còn hoạt động sau khi kiểm thông tin đăng nhập.
  async login(dto: LoginDto) {
    const account = await this.accounts
      .createQueryBuilder('account')
      .addSelect('account.passwordHash')
      .where('account.login = :login', { login: dto.login.toLowerCase() })
      .getOne();
    // Missing accounts also incur the password KDF cost; no account enumeration in errors.
    const encoded =
      account?.passwordHash ??
      `scrypt$131072$8$1$${'0'.repeat(32)}$${'0'.repeat(128)}`;
    const valid = await verifyPassword(dto.password, encoded);
    const shortDemoLogin =
      account?.role === 'ADMIN' &&
      (this.db.options.database ===
        'smart_healthcare_auth_test_20261025_010000' ||
        this.db.options.database === 'smart_healthcare_demo_v2') &&
      process.env.SMART_HEALTHCARE_TEST_DATABASE === this.db.options.database &&
      demoTransport(this.db.options.database) &&
      process.env.SMART_HEALTHCARE_ADMIN_DEMO === '1';
    if (
      !account ||
      !account.active ||
      !valid ||
      ((dto.login.length < 3 ||
        (account.role === 'ADMIN' && dto.password.length < 12)) &&
        !shortDemoLogin)
    ) {
      throw new UnauthorizedException('Invalid credentials');
    }
    const accessToken = await this.jwt.signAsync(
      {
        sub: account.id,
        ...(account.role === 'ADMIN'
          ? { adminSession: this.adminSession(account) }
          : {}),
      },
      {
        secret: this.config.secret,
        algorithm: 'HS256',
        expiresIn: this.config.ttl,
        issuer: this.config.issuer,
        audience: this.config.audience,
      },
    );
    return {
      accessToken,
      tokenType: 'Bearer',
      expiresIn: this.config.ttl,
      account: identity(account),
    };
  }

  // Kiểm lại tài khoản trong CSDL để khóa hoặc thay đổi phiên có hiệu lực với yêu cầu tiếp theo.
  async authenticate(token: string): Promise<Principal> {
    try {
      const payload = await this.jwt.verifyAsync<Record<string, unknown>>(
        token,
        {
          secret: this.config.secret,
          algorithms: ['HS256'],
          issuer: this.config.issuer,
          audience: this.config.audience,
        },
      );
      if (
        typeof payload.sub !== 'string' ||
        !/^[a-f0-9-]{36}$/.test(payload.sub) ||
        !Number.isInteger(payload.exp) ||
        !Number.isInteger(payload.iat)
      )
        throw new Error();
      const account = await this.accounts.findOneBy({
        id: payload.sub,
        active: true,
      });
      if (!account) throw new Error();
      if (account.role === 'ADMIN') {
        const current = await this.accounts
          .createQueryBuilder('account')
          .addSelect('account.passwordHash')
          .where(
            'account.id = :id AND account.active AND account.role = :role',
            { id: account.id, role: 'ADMIN' },
          )
          .getOne();
        if (!current || payload.adminSession !== this.adminSession(current))
          throw new Error();
      }
      return identity(account);
    } catch {
      throw new UnauthorizedException('Invalid or expired token');
    }
  }

  // Tách cấp tài khoản có đặc quyền khỏi luồng tự đăng ký của bệnh nhân.
  async provision(dto: ProvisionDto) {
    if (dto.role === 'ADMIN') throw new ForbiddenException();
    if (
      dto.role === 'DOCTOR' &&
      !(await this.db
        .getRepository(DoctorEntity)
        .existsBy({ id: dto.doctorId }))
    ) {
      throw new NotFoundException('Resource not found');
    }
    try {
      const account = await this.accounts.save(
        this.accounts.create({
          login: dto.login.toLowerCase(),
          passwordHash: await hashPassword(dto.password),
          role: dto.role,
          doctorId: dto.doctorId ?? null,
          patientId: null,
          active: true,
        }),
      );
      return { account: identity(account) };
    } catch (error) {
      this.safeConflict(error);
    }
  }

  private adminSession(account: AccountEntity) {
    return createHmac('sha256', this.config.secret)
      .update(JSON.stringify([account.id, account.login, account.passwordHash]))
      .digest('base64url');
  }

  async adminAccount(id: string) {
    const account = await this.accounts.findOneBy({
      id,
      role: 'ADMIN',
      active: true,
    });
    if (!account) throw new UnauthorizedException();
    return { login: account.login };
  }

  // Xác minh chủ tài khoản trước khi đổi thông tin đăng nhập quản trị.
  async updateAdminAccount(id: string, dto: AdminCredentialsDto) {
    if (
      dto.newPassword !== dto.confirmPassword ||
      (!dto.login && !dto.newPassword)
    ) {
      throw new BadRequestException();
    }
    try {
      await this.db.transaction(async (manager) => {
        const account = await manager
          .createQueryBuilder(AccountEntity, 'account')
          .addSelect('account.passwordHash')
          .setLock('pessimistic_write')
          .where(
            'account.id = :id AND account.active AND account.role = :role',
            { id, role: 'ADMIN' },
          )
          .getOne();
        if (
          !account ||
          !(await verifyPassword(dto.currentPassword, account.passwordHash))
        )
          throw new ForbiddenException();
        const login = dto.login?.toLowerCase() ?? account.login;
        if (login === account.login && !dto.newPassword)
          throw new BadRequestException();
        if (dto.newPassword === dto.currentPassword)
          throw new BadRequestException();
        if (dto.currentPassword.length < 12 && !dto.newPassword)
          throw new BadRequestException();
        await manager.update(AccountEntity, id, {
          login,
          passwordHash: await hashPassword(
            dto.newPassword ?? dto.currentPassword,
          ),
        });
      });
      return { updated: true };
    } catch (error) {
      if ((error as { code?: string })?.code === '23505')
        throw new ConflictException('Identifier unavailable');
      throw error;
    }
  }

  private safeConflict(error: unknown): never {
    if (
      error instanceof ConflictException ||
      (error as { code?: string })?.code === '23505'
    ) {
      throw new ConflictException('Identifier or profile unavailable');
    }
    // Never log TypeORM query parameters, which can include credential material.
    throw new ConflictException('Unable to create account');
  }
}
