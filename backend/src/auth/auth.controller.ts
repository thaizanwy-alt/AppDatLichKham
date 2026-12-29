import { Body, Controller, Get, HttpCode, Patch, Post } from '@nestjs/common';
import { Access, CurrentUser, Public } from './access';
import type { Principal } from './access';
import { AuthService } from './auth.service';
import {
  AdminCredentialsDto,
  LoginDto,
  ProvisionDto,
  RegisterDto,
} from './auth.dto';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}
  @Public() @Post('register') register(@Body() dto: RegisterDto) {
    return this.auth.register(dto);
  }
  @Public() @HttpCode(200) @Post('login') login(@Body() dto: LoginDto) {
    return this.auth.login(dto);
  }
  @Access('authenticated') @Get('me') me(@CurrentUser() user: Principal) {
    return { account: user };
  }
  @Access('admin') @Post('accounts') provision(@Body() dto: ProvisionDto) {
    return this.auth.provision(dto);
  }
  @Access('admin')
  @Get('admin-account')
  adminAccount(@CurrentUser() user: Principal) {
    return this.auth.adminAccount(user.id);
  }
  @Access('admin')
  @Patch('admin-account')
  updateAdminAccount(
    @CurrentUser() user: Principal,
    @Body() dto: AdminCredentialsDto,
  ) {
    return this.auth.updateAdminAccount(user.id, dto);
  }
}
