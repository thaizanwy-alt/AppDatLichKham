import { DataSource } from 'typeorm';
import { verifySchema } from './database/preflight';
import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import { SwaggerModule, DocumentBuilder } from '@nestjs/swagger';
import { NestExpressApplication } from '@nestjs/platform-express'; // 🌟 THÊM MỚI: Thư viện quản lý app Express
import { getDatabaseConnectionOptions } from './database/database.config';
import { authConfig } from './auth/auth.config';
import { trustProxySetting } from './auth/proxy';

import { policy } from './visits/workflow';
// Kiểm cấu hình và lịch sử schema trước khi lắng nghe, tránh phục vụ trên CSDL thiếu cột.
async function bootstrap() {
  policy();
  process.env.TZ = 'Asia/Ho_Chi_Minh';
  getDatabaseConnectionOptions();
  authConfig();
  const app = await NestFactory.create<NestExpressApplication>(AppModule);
  app.set('trust proxy', trustProxySetting());

  try {
    await verifySchema(app.get(DataSource));
  } catch {
    await app.close();
    throw new Error('Database schema or migration history is incompatible');
  }
  // Medical files are served only through the guarded appointment PDF endpoint.

  // The Docker web client uses the same-origin /api proxy; allow explicit CORS opt-in for LAN/tunnel hosts.
  const corsOrigins = process.env.CORS_ORIGINS?.split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
  if (corsOrigins?.length) {
    app.enableCors({
      origin: corsOrigins.includes('*') ? true : corsOrigins,
    });
  } else if (process.env.SMART_HEALTHCARE_CONTAINER_DEMO !== '6b') {
    app.enableCors();
  }

  // 📝 GIỮ NGUYÊN: Cấu hình Swagger cũ của Quý
  const config = new DocumentBuilder()
    .setTitle('My API')
    .setDescription('API description')
    .setVersion('1.0')
    .build();

  const document = SwaggerModule.createDocument(app, config);
  if (process.env.ENABLE_SWAGGER === 'true')
    SwaggerModule.setup('api', app, document);

  const host = process.env.API_HOST || '127.0.0.1';
  const port = Number(process.env.API_PORT ?? '3000');
  if (!Number.isInteger(port) || port < 1 || port > 65535)
    throw new Error('Invalid API_PORT');
  await app.listen(port, host);
  console.log(`🚀 Server listening at http://${host}:${port}`);
}
bootstrap().catch((error: unknown) => {
  const code = (error as { code?: string })?.code;
  // Static categories only: never print the exception, connection options or SQL.
  console.error(
    JSON.stringify({
      startupFailed: true,
      addressBusy: code === 'EADDRINUSE',
      bindDenied: code === 'EACCES',
      typeError: error instanceof TypeError,
    }),
  );
  console.error(
    'Backend startup failed; check DB_NAME, required columns and migration history.',
  );
  process.exitCode = 1;
});
