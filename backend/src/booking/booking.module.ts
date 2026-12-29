import { CareService } from '../handover/care.service';
import { CareController } from '../handover/care.controller';
import { Global, Module } from '@nestjs/common';
import { BookingService } from './booking.service';
import { BookingPdfService } from './booking-pdf.service';
import { VisitService } from '../visits/visit.service';
import { VisitPdfService } from '../visits/visit-pdf.service';
import {
  VisitController,
  NotificationController,
  FollowupController,
} from '../visits/visit.controller';
import { FollowupService } from '../visits/followup.service';
import { ClinicShiftController } from '../doctor/clinic-shift.controller';
import { ClinicShiftService } from '../doctor/clinic-shift.service';
import { AiModule } from '../ai/ai.module';

import { LeaveController } from '../leave/leave.controller';
import { LeaveService } from '../leave/leave.service';
import { ReassignmentService } from '../leave/reassignment.service';
@Global()
@Module({
  imports: [AiModule],
  controllers: [
    CareController,
    LeaveController,
    VisitController,
    NotificationController,
    FollowupController,
    ClinicShiftController,
  ],
  providers: [
    CareService,
    LeaveService,
    ReassignmentService,
    BookingService,
    BookingPdfService,
    VisitService,
    VisitPdfService,
    FollowupService,
    ClinicShiftService,
  ],
  exports: [BookingService, BookingPdfService, VisitService],
})
export class BookingModule {}
