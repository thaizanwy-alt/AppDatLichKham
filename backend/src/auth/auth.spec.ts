import { AccountEntity } from './account.entity';
import { offline } from '../../test/offline';
import { JwtService } from '@nestjs/jwt';
import { randomBytes } from 'node:crypto';
import { authConfig } from './auth.config';
import { hashPassword, verifyPassword } from './password';
import { safeResponse } from './response.interceptor';
import { AuthService } from './auth.service';
import { StreamableFile } from '@nestjs/common';

describe('Auth security (isolated, no database)', () => {
  it('requires a secret and bounded token lifetime', () => {
    expect(() => authConfig({})).toThrow('JWT_SECRET');
    expect(() =>
      authConfig({ JWT_SECRET: 'x'.repeat(32), JWT_ACCESS_TTL_SECONDS: '0' }),
    ).toThrow('JWT_ACCESS_TTL_SECONDS');
    expect(authConfig({ JWT_SECRET: 'x'.repeat(32) }).ttl).toBe(900);
  });
  it('uses salted scrypt, rejects wrong passwords and plaintext encodings', async () => {
    const password = randomBytes(24).toString('hex');
    const first = await hashPassword(password);
    const second = await hashPassword(password);
    expect(first).not.toBe(second);
    expect(first).not.toContain(password);
    expect(await verifyPassword(password, first)).toBe(true);
    expect(await verifyPassword('wrong-password', first)).toBe(false);
    expect(await verifyPassword(password, password)).toBe(false);
  }, 15000);
  it('strips nested credential fields and replaces internal PDF URLs', () => {
    expect(
      safeResponse({
        id: 5,
        apTime: 'test',
        aiDiagnosticPdf: '/uploads/pdfs/test.pdf',
        patient: { id: 7, password: 'synthetic', passwordHash: 'synthetic' },
      }),
    ).toEqual({
      id: 5,
      apTime: 'test',
      aiDiagnosticPdf: '/appointments/5/pdf',
      patient: { id: 7 },
    });
  });
  it('preserves guarded PDF streams through serialization', () => {
    const stream = new StreamableFile(Buffer.from('%PDF-synthetic'));
    expect(safeResponse(stream)).toBe(stream);
  });
  describe('JWT verification', () => {
    const saved = process.env.JWT_SECRET;
    const secret = randomBytes(48).toString('hex');
    const id = '9f564da2-7b41-42da-8cc0-50a88c1c68e4';
    const jwt = new JwtService();
    let auth: AuthService;
    const getOne = jest.fn();
    const query = {
      addSelect: jest.fn().mockReturnThis(),
      where: jest.fn().mockReturnThis(),
      getOne,
    };
    const repo = {
      findOneBy: jest.fn(),
      createQueryBuilder: jest.fn(() => query),
    };
    beforeEach(() => {
      process.env.JWT_SECRET = secret;
      repo.findOneBy.mockResolvedValue({
        id,
        role: 'PATIENT',
        patientId: 8,
        doctorId: null,
      });
      auth = new AuthService(
        Object.assign(offline().getRepository(AccountEntity), repo),
        offline(),
        jwt,
      );
    });
    afterAll(() => {
      if (saved === undefined) delete process.env.JWT_SECRET;
      else process.env.JWT_SECRET = saved;
    });
    it.each(['Tên QA 61', 'Q', '...'])(
      'rejects a registration name that would invalidate later profile edits (%s)',
      async (name) => {
        await expect(
          auth.register({
            name,
            phone: '0900000000',
            password: randomBytes(16).toString('hex'),
          }),
        ).rejects.toMatchObject({
          status: 400,
          issues: [expect.objectContaining({ field: 'name' })],
        });
      },
    );
    const sign = (
      options: import('@nestjs/jwt').JwtSignOptions = {},
      payload: Record<string, unknown> = { sub: id },
    ) =>
      jwt.sign(payload, {
        secret,
        algorithm: 'HS256',
        issuer: 'smart-healthcare',
        audience: 'smart-healthcare-api',
        expiresIn: 900,
        ...options,
      });
    it('takes role and profile from the account, not signed role claims', async () => {
      expect(
        (
          await auth.authenticate(
            sign({}, { sub: id, role: 'ADMIN', patientId: 99 }),
          )
        ).role,
      ).toBe('PATIENT');
    });
    it.each([
      'expired',
      'wrong-signature',
      'wrong-algorithm',
      'wrong-audience',
      'missing-exp',
      'malformed',
    ])('rejects %s token', async (kind) => {
      let token: string;
      if (kind === 'missing-exp')
        token = jwt.sign(
          { sub: id },
          {
            secret,
            issuer: 'smart-healthcare',
            audience: 'smart-healthcare-api',
          },
        );
      else if (kind === 'malformed') token = 'not-a-token';
      else
        token = sign(
          kind === 'expired'
            ? { expiresIn: -1 }
            : kind === 'wrong-signature'
              ? { secret: randomBytes(48).toString('hex') }
              : kind === 'wrong-algorithm'
                ? { algorithm: 'HS384' }
                : { audience: 'other' },
        );
      await expect(auth.authenticate(token)).rejects.toMatchObject({
        status: 401,
      });
    });
    it('rejects missing or inactive accounts', async () => {
      repo.findOneBy.mockResolvedValue(null);
      await expect(auth.authenticate(sign())).rejects.toMatchObject({
        status: 401,
      });
    });
    it('binds Admin tokens to the current credentials', async () => {
      const password = randomBytes(18).toString('hex');
      const admin = {
        id,
        role: 'ADMIN',
        login: 'synthetic-admin',
        active: true,
        passwordHash: await hashPassword(password),
        patientId: null,
        doctorId: null,
      };
      auth = new AuthService(
        Object.assign(offline().getRepository(AccountEntity), repo),
        offline(),
        jwt,
      );
      repo.findOneBy.mockResolvedValue(admin);
      getOne.mockResolvedValue(admin);
      const session = await auth.login({ login: admin.login, password });
      expect((await auth.authenticate(session.accessToken)).role).toBe('ADMIN');
      await expect(auth.authenticate(sign())).rejects.toMatchObject({
        status: 401,
      });
      getOne.mockResolvedValue({
        ...admin,
        passwordHash: await hashPassword(password),
      });
      await expect(
        auth.authenticate(session.accessToken),
      ).rejects.toMatchObject({ status: 401 });
    }, 15000);
    it.each([
      'smart_healthcare_auth_test_20261025_010000',
      'smart_healthcare_demo_v2',
    ])(
      'allows short Admin credentials only on the opted-in loopback API for %s',
      async (name) => {
        const env = process.env;
        process.env = {
          ...env,
          API_HOST: '127.0.0.1',
          SMART_HEALTHCARE_TEST_DATABASE: name,
        };
        const credentials = { login: 'x', password: 'z' };
        try {
          auth = new AuthService(
            Object.assign(offline().getRepository(AccountEntity), repo),
            offline(name),
            jwt,
          );
          getOne.mockResolvedValue({
            id,
            role: 'ADMIN',
            login: credentials.login,
            active: true,
            passwordHash: await hashPassword(credentials.password),
          });
          delete process.env.SMART_HEALTHCARE_ADMIN_DEMO;
          await expect(auth.login(credentials)).rejects.toMatchObject({
            status: 401,
          });
          process.env.SMART_HEALTHCARE_ADMIN_DEMO = '1';
          process.env.API_HOST = '0.0.0.0';
          await expect(auth.login(credentials)).rejects.toMatchObject({
            status: 401,
          });
          process.env.API_HOST = '127.0.0.1';
          process.env.SMART_HEALTHCARE_TEST_DATABASE = 'dacn_db';
          await expect(auth.login(credentials)).rejects.toMatchObject({
            status: 401,
          });
          process.env.SMART_HEALTHCARE_TEST_DATABASE = name;
          await expect(auth.login(credentials)).resolves.toHaveProperty(
            'accessToken',
          );
        } finally {
          process.env = env;
        }
      },
      15000,
    );
  });
});
