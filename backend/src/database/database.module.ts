import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { getDatabaseConnectionOptions } from './database.config';

@Module({
  imports: [
    TypeOrmModule.forRoot({
      ...getDatabaseConnectionOptions(),
      installExtensions: false,
      logging: false,
      entities: [__dirname + '/**/*.entity{.ts,.js}'],
      logger: 'advanced-console',
      autoLoadEntities: true,
    }),
  ],
  exports: [TypeOrmModule],
})
export class DatabaseModule {}
