import {
  BadRequestException,
  Controller,
  Get,
  Post,
  Patch,
  Body,
  Param,
  ParseIntPipe,
  Res,
  StreamableFile,
  Query,
} from '@nestjs/common';
import type { Response } from 'express';
import { Access, CurrentUser } from '../auth/access';
import type { Principal } from '../auth/access';
import {
  VisitActionDto,
  RejectVisitDto,
  CancelVisitDto,
  CorrectionDto,
  EncounterDto,
  NotificationQueryDto,
} from './visit.dto';
import { VisitService } from './visit.service';
import { VisitPdfService } from './visit-pdf.service';
import { FollowupService } from './followup.service';
import { FollowupProposalDto, EditFollowupDto } from './followup.dto';
@Controller('visits')
export class VisitController {
  constructor(
    private readonly visits: VisitService,
    private readonly pdf: VisitPdfService,
    private readonly followups: FollowupService,
  ) {}
  @Access('authenticated') @Post(':id/followup-recommendation') propose(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
    @Body() dto: FollowupProposalDto,
  ) {
    return this.followups.save(id, user, dto);
  }
  @Access('authenticated') @Get(':id/prior-result') prior(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.priorResult(id, user);
  }
  @Access('authenticated') @Get(':id') read(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.read(id, user);
  }
  @Access('authenticated') @Post(':id/check-in') checkIn(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: VisitActionDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'CHECKED_IN', dto);
  }
  @Access('authenticated') @Post(':id/start') start(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: VisitActionDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'STARTED', dto);
  }
  @Access('authenticated') @Post(':id/no-show') noShow(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: VisitActionDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'MISSED', dto);
  }
  @Access('authenticated') @Post(':id/confirm') confirm(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: VisitActionDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'CONFIRMED', dto);
  }
  @Access('authenticated') @Post(':id/reject') reject(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: RejectVisitDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'REJECTED', dto);
  }
  @Access('authenticated') @Post(':id/cancel') cancel(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: CancelVisitDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'CLINIC_CANCEL', dto);
  }
  @Access('authenticated') @Post(':id/draft') draft(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: EncounterDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'DRAFT', dto);
  }
  @Access('authenticated') @Post(':id/complete') complete(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: EncounterDto,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.action(id, user, 'RESULT_AVAILABLE', dto);
  }
  @Access('authenticated') @Get(':id/versions') versions(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.versions(id, user);
  }
  @Access('authenticated') @Post(':id/corrections') correct(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
    @Body() dto: CorrectionDto,
  ) {
    return this.visits.correct(id, user, dto);
  }
  @Access('authenticated')
  @Get([':id/result-pdf', ':id/versions/:version/result-pdf'])
  async result(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
    @Res({ passthrough: true }) res: Response,
    @Param('version') version?: string,
  ) {
    if (
      version !== undefined &&
      (!/^[1-9][0-9]*$/.test(version) || Number(version) > 2147483647)
    )
      throw new BadRequestException();
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return new StreamableFile(
      await this.pdf.bytes(id, user, version ? Number(version) : undefined),
      {
        type: 'application/pdf',
        disposition: `attachment; filename="result-${id}${version ? '-v' + version : ''}.pdf"`,
      },
    );
  }
}
@Controller('notifications')
export class NotificationController {
  constructor(private readonly visits: VisitService) {}
  @Access('patient') @Get() list(
    @CurrentUser() user: Principal,
    @Query() query: NotificationQueryDto,
  ) {
    return this.visits.notifications(user, query);
  }
  @Access('patient') @Get('unread-count') count(
    @CurrentUser() user: Principal,
  ) {
    return this.visits.notificationCount(user);
  }
  @Access('patient') @Patch('read-all') readAll(
    @CurrentUser() user: Principal,
  ) {
    return this.visits.readAllNotifications(user);
  }
  @Access('patient') @Patch(':id/read') read(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.visits.readNotification(id, user);
  }
}
@Controller('followups')
export class FollowupController {
  constructor(private readonly followups: FollowupService) {}
  @Access('authenticated') @Get(':id') read(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
  ) {
    return this.followups.read(id, user);
  }
  @Access('authenticated') @Patch(':id') async edit(
    @Param('id', ParseIntPipe) id: number,
    @CurrentUser() user: Principal,
    @Body() dto: EditFollowupDto,
  ) {
    const r = await this.followups.read(id, user);
    return this.followups.save(r.sourceAppointmentId, user, dto, true);
  }
}
