import {
  Controller,
  Get,
  Header,
  HttpCode,
  HttpException,
  HttpStatus,
  Injectable,
  NotFoundException,
  Param,
  Post,
  ServiceUnavailableException,
} from '@nestjs/common';
import { execFile } from 'node:child_process';
import { isAbsolute, resolve } from 'node:path';
import { promisify } from 'node:util';
import { Access } from '../auth/access';
import { demoScope, inferLocal } from '../ai/skin-worker';

const execute = promisify(execFile);
const checkpointVersion = 'finetune-v3-best-epoch3';
const checkpointSha256 =
  '0cc3ace906f6b02f0b4ad363928d4540fe702ef3485e719be24f0c7fea778cdc';
const labels = ['Tinea Corporis', 'Psoriasis'];
const samples = [
  { id: 'synthetic-ring', title: 'Hình vòng tròn tổng hợp' },
  { id: 'synthetic-grid', title: 'Hình lưới tổng hợp' },
];

@Injectable()
export class AdminImageResearchService {
  private running = false;

  catalog() {
    return {
      samples,
      checkpointVersion,
      checkpointSha256,
      app_activation_allowed: false,
    };
  }

  async predict(id: string) {
    if (!samples.some((sample) => sample.id === id))
      throw new NotFoundException();
    const python = process.env.AI_IMAGE_RESEARCH_PYTHON;
    const researchRoot = process.env.AI_IMAGE_RESEARCH_ROOT;
    const bridge = demoScope();
    if (
      !bridge &&
      (!python ||
        !researchRoot ||
        !isAbsolute(python) ||
        !isAbsolute(researchRoot))
    ) {
      throw new ServiceUnavailableException();
    }
    if (this.running)
      throw new HttpException(
        'Too many requests',
        HttpStatus.TOO_MANY_REQUESTS,
      );
    this.running = true;
    try {
      const env: NodeJS.ProcessEnv = {};
      for (const key of [
        'SystemRoot',
        'WINDIR',
        'TEMP',
        'TMP',
        'HOME',
        'USERPROFILE',
        'LOCALAPPDATA',
        'PATH',
      ]) {
        if (process.env[key]) env[key] = process.env[key];
      }
      const { stdout } = bridge
        ? { stdout: JSON.stringify(await inferLocal(id)) }
        : await execute(
            python!,
            [
              '-I',
              '-B',
              '-X',
              'utf8',
              resolve('scripts/admin-image-research.py'),
              researchRoot!,
              id,
            ],
            { env, timeout: 90_000, maxBuffer: 64 * 1024, windowsHide: true },
          );
      const { scores, preview } = JSON.parse(stdout) as {
        scores: unknown;
        preview: unknown;
      };
      if (
        !Array.isArray(scores) ||
        scores.length !== labels.length ||
        !scores.every(
          (score) =>
            typeof score === 'number' &&
            Number.isFinite(score) &&
            score >= 0 &&
            score <= 1,
        ) ||
        Math.abs(scores[0] + scores[1] - 1) > 1e-5 ||
        typeof preview !== 'string' ||
        !/^[A-Za-z0-9+/]+={0,2}$/.test(preview) ||
        !Buffer.from(preview, 'base64')
          .subarray(0, 8)
          .equals(Buffer.from('89504e470d0a1a0a', 'hex'))
      ) {
        throw new Error('Invalid inference output');
      }
      return {
        sampleId: id,
        predictedLabel: labels[scores[1] > scores[0] ? 1 : 0],
        modelScores: labels.map((label, index) => ({
          label,
          score: scores[index] as number,
        })),
        previewPngBase64: preview,
        checkpointVersion,
        checkpointSha256,
        app_activation_allowed: false,
      };
    } catch {
      // Keep process output, local paths and model internals out of HTTP errors.
      throw new ServiceUnavailableException();
    } finally {
      this.running = false;
    }
  }
}

@Access('admin')
@Controller('admin/image-research')
export class AdminImageResearchController {
  constructor(private readonly research: AdminImageResearchService) {}

  @Get('samples')
  @Header('Cache-Control', 'no-store')
  samples() {
    return this.research.catalog();
  }

  @Post('samples/:id/predict')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  predict(@Param('id') id: string) {
    return this.research.predict(id);
  }
}

@Access('patient')
@Controller('ai/image-research')
export class PatientImageResearchController {
  constructor(private readonly research: AdminImageResearchService) {}

  @Get('samples')
  @Header('Cache-Control', 'no-store')
  samples() {
    return this.research.catalog();
  }

  @Post('samples/:id/predict')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  predict(@Param('id') id: string) {
    return this.research.predict(id);
  }
}
