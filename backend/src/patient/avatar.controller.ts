import {
  Controller,
  Get,
  Header,
  Param,
  ParseIntPipe,
  Post,
  StreamableFile,
  UploadedFile,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Access } from '../auth/access';
import { AvatarService, AVATAR_MAX_BYTES } from './avatar.service';
import { PatientService } from './patient.service';

@Controller('patient/:id/avatar')
export class AvatarController {
  constructor(
    private readonly avatars: AvatarService,
    private readonly patients: PatientService,
  ) {}
  @Access('patient-avatar')
  @Post()
  @UseInterceptors(
    FileInterceptor('avatar', {
      limits: { fileSize: AVATAR_MAX_BYTES, files: 1, fields: 0, parts: 2 },
    }),
  )
  async upload(
    @Param('id', ParseIntPipe) id: number,
    @UploadedFile() file?: { buffer: Buffer },
  ) {
    await this.avatars.save(id, file?.buffer);
    return this.patients.getPatientById(id);
  }
  @Access('patient-avatar')
  @Get(':key')
  @Header('Cache-Control', 'private, no-store')
  @Header('Vary', 'Authorization')
  @Header('X-Content-Type-Options', 'nosniff')
  async image(
    @Param('id', ParseIntPipe) id: number,
    @Param('key') key: string,
  ) {
    return new StreamableFile(await this.avatars.read(id, key), {
      type: 'image/jpeg',
      disposition: 'inline; filename="avatar.jpg"',
    });
  }
}
