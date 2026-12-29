import {
  Body,
  Controller,
  Get,
  HttpCode,
  Post,
  Query,
  Delete,
  Param,
  ParseIntPipe,
  ParseUUIDPipe,
  BadRequestException,
  StreamableFile,
  Header,
  Headers,
  UploadedFile,
  UseInterceptors,
  UseFilters,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Access, CurrentUser } from '../auth/access';
import type { Principal } from '../auth/access';
import { AiService, AI_IMAGE_LIMIT, normalizeAiImage } from './ai.service';
import { previewSkin } from './skin-preview';
import { catalogue, skinTurn } from './skin-chat';
import {
  CreateConversationDto,
  AiMessageDto,
  SymptomSummaryDto,
} from './ai.dto';
import { AiHttpFilter } from './ai-http.filter';
import { AiPdfService } from './ai-pdf.service';
@UseFilters(AiHttpFilter)
@Controller('ai')
export class AiController {
  @Access('patient')
  @Get('skin-chat/samples/:id')
  @Header('Cache-Control', 'private, no-store')
  async skinSample(@Param('id') id: string) {
    return new StreamableFile(await catalogue(id), { type: 'image/jpeg' });
  }
  @Access('patient')
  @Post('skin-chat/turn')
  @Header('Cache-Control', 'private, no-store')
  @UseInterceptors(
    FileInterceptor('image', {
      limits: {
        files: 1,
        fileSize: AI_IMAGE_LIMIT,
        fields: 6,
        fieldSize: 6000,
      },
    }),
  )
  skinChat(
    @CurrentUser() user: Principal,
    @Headers('authorization') auth: string,
    @Body() body: Record<string, unknown>,
    @UploadedFile() f?: { buffer: Buffer },
  ) {
    return skinTurn(
      user.patientId!,
      auth,
      body ?? {},
      f?.buffer,
      normalizeAiImage,
    );
  }
  constructor(
    private readonly ai: AiService,
    private readonly pdf: AiPdfService,
  ) {}
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Get('capabilities')
  capabilities(@CurrentUser() u: Principal) {
    return this.ai.capabilities(u.patientId!);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('symptom-summary/preview')
  @HttpCode(200)
  previewSymptomSummary(
    @CurrentUser() u: Principal,
    @Body() dto: SymptomSummaryDto,
  ) {
    return this.ai.previewSymptomSummary(u.patientId!, dto);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Get('symptom-summary/cases')
  symptomSummaryCases(@CurrentUser() u: Principal) {
    return this.ai.symptomSummaryCases(u.patientId!);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('symptom-summary/cases/:id/preview')
  @HttpCode(200)
  previewSummaryCase(
    @CurrentUser() u: Principal,
    @Param('id') id: string,
    @Body() body: unknown,
  ) {
    if (
      !body ||
      typeof body !== 'object' ||
      Array.isArray(body) ||
      Object.keys(body).length !== 2 ||
      !('consent' in body) ||
      body.consent !== true ||
      !('provider' in body) ||
      (body.provider !== 'GROQ' && body.provider !== 'GEMINI')
    ) {
      throw new BadRequestException();
    }
    return this.ai.previewSummaryCase(u.patientId!, id, body.provider);
  }
  @Access('patient')
  @Delete('symptom-summary/results/:id')
  @HttpCode(204)
  discardSymptomSummary(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return this.ai.discardSummaryResult(u.patientId!, id);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Get('conversations')
  list(@CurrentUser() u: Principal) {
    return this.ai.list(u.patientId!);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('conversations')
  create(@CurrentUser() u: Principal, @Body() d: CreateConversationDto) {
    return this.ai.create(u.patientId!, d.title);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Get('conversations/:id')
  read(@CurrentUser() u: Principal, @Param('id', ParseIntPipe) id: number) {
    return this.ai.read(id, u.patientId!);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Delete('conversations/:id')
  hide(@CurrentUser() u: Principal, @Param('id', ParseIntPipe) id: number) {
    return this.ai.hide(id, u.patientId!);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('conversations/:id/messages')
  send(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
    @Body() d: AiMessageDto,
  ) {
    return this.ai.send(id, u.patientId!, d);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('skin-demo/preview')
  @HttpCode(200)
  @UseInterceptors(
    FileInterceptor('image', {
      limits: { fileSize: AI_IMAGE_LIMIT, files: 1, fields: 0, parts: 2 },
    }),
  )
  async previewImage(
    @CurrentUser() u: Principal,
    @Query('consent') consent: string,
    @UploadedFile() f?: { buffer: Buffer },
  ) {
    if (consent !== 'research-v3') throw new BadRequestException();
    return previewSkin(
      u.patientId!,
      async () => (await normalizeAiImage(f?.buffer)).data,
    );
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('patient')
  @Post('images')
  @UseInterceptors(
    FileInterceptor('image', {
      limits: { fileSize: AI_IMAGE_LIMIT, files: 1, fields: 0, parts: 2 },
    }),
  )
  upload(@CurrentUser() u: Principal, @UploadedFile() f?: { buffer: Buffer }) {
    return this.ai.upload(u.patientId!, f?.buffer);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('authenticated')
  @Get('images/:id')
  @Header('X-Content-Type-Options', 'nosniff')
  async image(
    @CurrentUser() u: Principal,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return new StreamableFile(await this.ai.image(id, u), {
      type: 'image/jpeg',
    });
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('authenticated')
  @Get('assessments/:id')
  report(@CurrentUser() u: Principal, @Param('id', ParseIntPipe) id: number) {
    return this.ai.report(id, u);
  }
  @Header('Cache-Control', 'private, no-store')
  @Access('authenticated')
  @Get('assessments/:id/pdf')
  async pdfBytes(
    @CurrentUser() u: Principal,
    @Param('id', ParseIntPipe) id: number,
  ) {
    return new StreamableFile(await this.pdf.bytes(id, u), {
      type: 'application/pdf',
      disposition: `attachment; filename="ai-report-${id}.pdf"`,
    });
  }
}
