import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
} from '@nestjs/common';
import { BookingError } from '../booking/booking.rules';
import { ProfileError } from '../patient/profile.rules';
import { AvatarError } from '../patient/avatar.service';
import { VisitError } from '../visits/visit.rules';
import { ShiftError } from '../doctor/clinic-policy';
import { AdminError } from '../admin/admin.service';

@Catch()
export class SafeErrorFilter implements ExceptionFilter {
  catch(error: unknown, host: ArgumentsHost) {
    const response = host
      .switchToHttp()
      .getResponse<import('express').Response>();
    const outer = error && typeof error === 'object' ? error : {};
    const inner =
      'driverError' in outer &&
      outer.driverError &&
      typeof outer.driverError === 'object'
        ? outer.driverError
        : {};
    const dbCode =
      ('code' in outer ? outer.code : null) ??
      ('code' in inner ? inner.code : null);
    const constraint =
      ('constraint' in outer ? outer.constraint : null) ??
      ('constraint' in inner ? inner.constraint : null);
    if (dbCode === '23505' && constraint === 'followup_one_active')
      error = new VisitError('FOLLOWUP_ACTIVE');
    // PostgreSQL has aborted the deadlock victim transaction. Report a safe
    // conflict; never retry clinical mutations silently or return raw SQL.
    if (dbCode === '40P01') error = new VisitError('RETRYABLE_TRANSACTION');
    if (
      dbCode === '23P01' &&
      typeof constraint === 'string' &&
      ['booking_doctor_no_overlap', 'booking_patient_no_overlap'].includes(
        constraint,
      )
    )
      error = new BookingError('APPOINTMENT_CONFLICT');
    if (dbCode === '23514' && constraint === 'booking_cancel_state')
      error = new BookingError('APPOINTMENT_NOT_EDITABLE');
    const status = error instanceof HttpException ? error.getStatus() : 500;
    const messages: Record<number, string> = {
      400: 'Invalid request',
      401: 'Authentication required or invalid',
      403: 'Forbidden',
      404: 'Resource not found',
      409: 'Conflict',
      410: 'Endpoint retired',
      429: 'Too many requests',
    };
    // Do not emit SQL, parameters, credentials, medical content, or request bodies.
    response.status(status).setHeader('Cache-Control', 'no-store');
    response.json(
      error instanceof AdminError ||
        error instanceof ShiftError ||
        error instanceof BookingError ||
        error instanceof ProfileError ||
        error instanceof AvatarError ||
        error instanceof VisitError
        ? error.getResponse()
        : {
            statusCode: status,
            message: messages[status] ?? 'Internal server error',
          },
    );
  }
}
