import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
} from '@nestjs/common';
/** Never log DB query parameters, prompt content or private image details. */
@Catch()
export class AiHttpFilter implements ExceptionFilter {
  catch(error: unknown, host: ArgumentsHost) {
    const res = host.switchToHttp().getResponse<import('express').Response>();
    let status = 503,
      code = 'AI_UNAVAILABLE';
    if (error instanceof HttpException) {
      status = error.getStatus();
      const body = error.getResponse();
      const supplied =
        typeof body === 'object' && 'code' in body ? body.code : undefined;
      code =
        typeof supplied === 'string' && /^[A-Z_]{1,64}$/.test(supplied)
          ? supplied
          : status === 413
            ? 'AI_IMAGE_TOO_LARGE'
            : status === 404
              ? 'NOT_FOUND'
              : status === 400
                ? 'AI_INVALID_REQUEST'
                : 'AI_REQUEST_FAILED';
    }
    res.status(status).json({ statusCode: status, code });
  }
}
