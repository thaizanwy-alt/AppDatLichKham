import {
  Controller,
  Get,
  NotFoundException,
  Param,
  ParseIntPipe,
  StreamableFile,
} from '@nestjs/common';
import { DataSource } from 'typeorm';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { Public } from '../auth/access';

const catalog = new Set([
  'bs-an.png',
  'bs-linh.png',
  'bs-minh.png',
  'bs-ha.png',
  'bs-khoa.png',
]);

@Controller('doctor')
export class DoctorAvatarController {
  constructor(private readonly db: DataSource) {}

  @Public()
  @Get(':doctorId/avatar/:file')
  async read(
    @Param('doctorId', ParseIntPipe) id: number,
    @Param('file') file: string,
  ) {
    if (!catalog.has(file)) throw new NotFoundException();
    const reference = `/doctor/${id}/avatar/${file}`;
    const [doctor] = await this.db.query<{ id: number }[]>(
      "SELECT id FROM doctor WHERE id=$1 AND avatar=$2 AND to_jsonb(doctor)->>'archivedAt' IS NULL",
      [id, reference],
    );
    if (!doctor) throw new NotFoundException();
    const root = resolve(process.env.DOCTOR_ASSET_DIR ?? 'assets/demo-doctors');
    try {
      return new StreamableFile(await readFile(resolve(root, file)), {
        type: 'image/png',
      });
    } catch {
      throw new NotFoundException();
    }
  }
}
