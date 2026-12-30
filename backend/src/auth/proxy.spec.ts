import { Controller, Get, Module, Req } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import type { NestExpressApplication } from '@nestjs/platform-express';
import type { Request } from 'express';
import request from 'supertest';
import { trustProxySetting } from './proxy';

@Controller('ip-check')
class IpCheckController {
  @Get()
  getIp(@Req() req: Request) {
    return { ip: req.ip };
  }
}

@Module({
  controllers: [IpCheckController],
})
class IpCheckModule {}

describe('trustProxySetting', () => {
  it('defaults to loopback outside container demo 6b', () => {
    expect(trustProxySetting({})).toBe('loopback');
  });

  it('defaults to loopback and uniquelocal inside container demo 6b', () => {
    expect(trustProxySetting({ SMART_HEALTHCARE_CONTAINER_DEMO: '6b' })).toBe(
      'loopback, uniquelocal',
    );
  });

  it('supports explicit boolean, hop count, and subnet strings', () => {
    expect(trustProxySetting({ TRUST_PROXY: 'false' })).toBe(false);
    expect(trustProxySetting({ TRUST_PROXY: '0' })).toBe(false);
    expect(trustProxySetting({ TRUST_PROXY: 'true' })).toBe(true);
    expect(trustProxySetting({ TRUST_PROXY: '2' })).toBe(2);
    expect(trustProxySetting({ TRUST_PROXY: '10.0.0.0/8' })).toBe('10.0.0.0/8');
  });

  it('resolves distinct client IPs from X-Forwarded-For behind a local proxy', async () => {
    const app = await NestFactory.create<NestExpressApplication>(
      IpCheckModule,
      { logger: false },
    );
    app.set(
      'trust proxy',
      trustProxySetting({ SMART_HEALTHCARE_CONTAINER_DEMO: '6b' }),
    );
    await app.init();
    try {
      const server = app.getHttpServer() as Parameters<typeof request>[0];
      const first = await request(server)
        .get('/ip-check')
        .set('X-Forwarded-For', '203.0.113.10')
        .expect(200);
      const second = await request(server)
        .get('/ip-check')
        .set('X-Forwarded-For', '198.51.100.25')
        .expect(200);
      expect(first.body).toEqual({ ip: '203.0.113.10' });
      expect(second.body).toEqual({ ip: '198.51.100.25' });
    } finally {
      await app.close();
    }
  });
});
