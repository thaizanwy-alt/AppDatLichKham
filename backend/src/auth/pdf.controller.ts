import {
  Controller,
  Get,
  NotFoundException,
  Param,
  ParseIntPipe,
  Res,
  StreamableFile,
} from '@nestjs/common';
import { DataSource } from 'typeorm';
import { createReadStream } from 'node:fs';
import { realpath, stat } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import type { Response } from 'express';
import { Access, CurrentUser } from './access';
import type { Principal } from './access';
import { AppointmentEntity } from '../patient/entities/appointment.entity';
import { BookingPdfService } from '../booking/booking-pdf.service';

@Controller('appointments')
export class PdfController {
  constructor(
    private readonly db: DataSource,
    private readonly bookingPdf: BookingPdfService,
  ) {}
  // Phiếu hẹn được kiểm quyền trước khi xuất, tách khỏi phiếu kết quả theo phiên bản.
  @Access('pdf')
  @Get(':id/pdf')
  async download(
    @Param('id', ParseIntPipe) id: number,
    @Res({ passthrough: true }) res: Response,
    @CurrentUser() user: Principal,
  ) {
    const appointment = await this.db
      .getRepository(AppointmentEntity)
      .findOneBy({ id });
    if (
      !appointment ||
      !(
        (user.role === 'PATIENT' && appointment.patientId === user.patientId) ||
        (user.role === 'DOCTOR' && appointment.doctorId === user.doctorId)
      )
    )
      throw new NotFoundException('Resource not found');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    if (appointment?.bookingManaged) {
      // Use the same row for authorization and content during reschedule.
      // TypeORM's Date represents its local wall fields, not an ISO offset.
      const wall = appointment.apTime;
      const pad = (n: number) => String(n).padStart(2, '0');
      const stamp = `${wall.getFullYear()}-${pad(wall.getMonth() + 1)}-${pad(wall.getDate())}T${pad(wall.getHours())}:${pad(wall.getMinutes())}:${pad(wall.getSeconds())}+07:00`;
      return new StreamableFile(
        await this.bookingPdf.fromRecord({ ...appointment, apTime: stamp }),
        {
          type: 'application/pdf',
          disposition: `attachment; filename="appointment-${id}.pdf"`,
        },
      );
    }
    const match = /^\/uploads\/pdfs\/([A-Za-z0-9_-]+\.pdf)$/.exec(
      appointment?.aiDiagnosticPdf ?? '',
    );
    if (!match) throw new NotFoundException('Resource not found');
    try {
      const root = await realpath(join(process.cwd(), 'uploads', 'pdfs'));
      const file = await realpath(join(root, match[1]));
      if (dirname(file) !== root || !(await stat(file)).isFile())
        throw new Error();
      res.setHeader('Cache-Control', 'no-store');
      res.setHeader('X-Content-Type-Options', 'nosniff');
      return new StreamableFile(createReadStream(file), {
        type: 'application/pdf',
        disposition: `attachment; filename="appointment-${id}.pdf"`,
      });
    } catch {
      throw new NotFoundException('Resource not found');
    }
  }
}
