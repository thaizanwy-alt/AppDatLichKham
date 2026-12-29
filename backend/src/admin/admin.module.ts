import { Module } from '@nestjs/common';
import { AdminController } from './admin.controller';
import { AdminService } from './admin.service';
import {
  AdminImageResearchController,
  AdminImageResearchService,
  PatientImageResearchController,
} from './admin-image-research';

@Module({
  controllers: [
    AdminController,
    AdminImageResearchController,
    PatientImageResearchController,
  ],
  providers: [AdminService, AdminImageResearchService],
  exports: [AdminService],
})
export class AdminModule {}
