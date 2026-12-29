import {
  CallHandler,
  ExecutionContext,
  Injectable,
  NestInterceptor,
  StreamableFile,
} from '@nestjs/common';
import { map } from 'rxjs/operators';

// Loại trường nội bộ khi chuyển đối tượng sang dữ liệu trả cho ứng dụng.
export function safeResponse(value: unknown): unknown {
  if (
    value === null ||
    typeof value !== 'object' ||
    value instanceof Date ||
    value instanceof StreamableFile ||
    Buffer.isBuffer(value)
  )
    return value;
  if (Array.isArray(value)) return value.map(safeResponse);
  const props: Record<string, unknown> = Object.fromEntries(
    Object.entries(value),
  );
  const output: Record<string, unknown> = {};
  for (const [key, entry] of Object.entries(props)) {
    if (/password|passwordhash/i.test(key)) continue;
    output[key] =
      key === 'aiDiagnosticPdf' &&
      (entry || props.bookingManaged) &&
      typeof props.id === 'number' &&
      Number.isInteger(props.id) &&
      props.apTime
        ? `/appointments/${props.id}/pdf`
        : safeResponse(entry);
  }
  return output;
}
@Injectable()
export class SafeResponseInterceptor implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler) {
    context
      .switchToHttp()
      .getResponse<import('express').Response>()
      .setHeader('Cache-Control', 'no-store');
    return next.handle().pipe(map(safeResponse));
  }
}
