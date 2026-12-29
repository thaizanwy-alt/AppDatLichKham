import { Global, Module, ValidationPipe } from '@nestjs/common';
import { APP_FILTER, APP_GUARD, APP_INTERCEPTOR, APP_PIPE } from '@nestjs/core';
import { TypeOrmModule } from '@nestjs/typeorm';
import { JwtModule } from '@nestjs/jwt';
import { AccountEntity } from './account.entity';
import { AuthService } from './auth.service';
import { AuthGuard } from './auth.guard';
import { AuthController } from './auth.controller';
import { SafeResponseInterceptor } from './response.interceptor';
import { SafeErrorFilter } from './safe-error.filter';
import { PdfController } from './pdf.controller';

@Global()
@Module({
  imports: [TypeOrmModule.forFeature([AccountEntity]), JwtModule.register({})],
  controllers: [AuthController, PdfController],
  providers: [
    AuthService,
    { provide: APP_GUARD, useClass: AuthGuard },
    {
      provide: APP_PIPE,
      useFactory: () =>
        new ValidationPipe({
          transform: true,
          whitelist: true,
          forbidNonWhitelisted: true,
          forbidUnknownValues: true,
          validationError: { target: false, value: false },
        }),
    },
    { provide: APP_INTERCEPTOR, useClass: SafeResponseInterceptor },
    { provide: APP_FILTER, useClass: SafeErrorFilter },
  ],
  exports: [AuthService],
})
export class AuthModule {}
