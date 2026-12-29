import { Module } from '@nestjs/common';
import { AiController } from './ai.controller';
import { AiService } from './ai.service';
import { AiInference } from './ai-inference';
import { AiPdfService } from './ai-pdf.service';
@Module({
  controllers: [AiController],
  providers: [AiService, AiInference, AiPdfService],
  exports: [AiService],
})
export class AiModule {}
