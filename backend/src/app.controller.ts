import { Controller, Get } from '@nestjs/common';
import { AppService } from './app.service';
import { ApiTags } from '@nestjs/swagger';
import { DataSource } from 'typeorm';
import { Access, Public } from './auth/access';

@ApiTags('test-db')
@Controller()
export class AppController {
  constructor(
    private readonly appService: AppService,
    private dataSource: DataSource,
  ) {}

  @Public()
  @Get('/hello')
  getHello(): string {
    return this.appService.getHello();
  }
  @Access('admin')
  @Get('db-check')
  async checkDB(): Promise<{ connected: boolean }> {
    try {
      await this.dataSource.query('SELECT 1');
      return { connected: true };
    } catch {
      return { connected: false };
    }
  }
}
