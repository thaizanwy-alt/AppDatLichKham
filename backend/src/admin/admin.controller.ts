import {
  Body,
  Controller,
  Delete,
  Get,
  Header,
  Param,
  ParseIntPipe,
  Patch,
  Post,
  Put,
  Query,
  StreamableFile,
  UploadedFile,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Access } from '../auth/access';
import {
  AdminAppointmentsQuery,
  AdminCreateDoctorDto,
  AdminDayQuery,
  AdminPatientsQuery,
  AdminUpdateDoctorDto,
  DoctorActiveDto,
  DoctorCredentialDto,
} from './admin.dto';
import { AdminService } from './admin.service';
import { PROOF_MAX_BYTES } from './credential-proof';

@Access('admin')
@Controller('admin')
export class AdminController {
  constructor(private readonly admin: AdminService) {}

  @Get('summary')
  summary(@Query() query: AdminDayQuery) {
    return this.admin.summary(query.date);
  }

  @Get('patients')
  patients(@Query() query: AdminPatientsQuery) {
    return this.admin.patients(query);
  }

  @Get('patients/:id')
  patient(@Param('id', ParseIntPipe) id: number) {
    return this.admin.patient(id);
  }

  @Get('appointments')
  appointments(@Query() query: AdminAppointmentsQuery) {
    return this.admin.appointments(query);
  }

  @Get('appointments/:id')
  appointment(@Param('id', ParseIntPipe) id: number) {
    return this.admin.appointment(id);
  }

  @Get('doctors')
  doctors() {
    return this.admin.doctors();
  }

  @Get('doctors/:id')
  doctor(@Param('id', ParseIntPipe) id: number) {
    return this.admin.doctor(id);
  }

  @Post('doctors')
  createDoctor(@Body() dto: AdminCreateDoctorDto) {
    return this.admin.createDoctor(dto);
  }

  @Patch('doctors/:id')
  updateDoctor(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: AdminUpdateDoctorDto,
  ) {
    return this.admin.updateDoctor(id, dto);
  }

  @Patch('doctors/:id/active')
  setActive(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: DoctorActiveDto,
  ) {
    return this.admin.setDoctorActive(id, dto.active);
  }

  @Delete('doctors/:id')
  archive(@Param('id', ParseIntPipe) id: number) {
    return this.admin.archiveDoctor(id);
  }

  @Get('doctors/:id/credentials')
  credentials(@Param('id', ParseIntPipe) id: number) {
    return this.admin.credentials(id);
  }

  @Post('doctors/:id/credentials')
  createCredential(
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: DoctorCredentialDto,
  ) {
    return this.admin.createCredential(id, dto);
  }

  @Put('doctors/:id/credentials/:credentialId')
  updateCredential(
    @Param('id', ParseIntPipe) id: number,
    @Param('credentialId', ParseIntPipe) credentialId: number,
    @Body() dto: DoctorCredentialDto,
  ) {
    return this.admin.updateCredential(id, credentialId, dto);
  }

  @Delete('doctors/:id/credentials/:credentialId')
  deleteCredential(
    @Param('id', ParseIntPipe) id: number,
    @Param('credentialId', ParseIntPipe) credentialId: number,
  ) {
    return this.admin.deleteCredential(id, credentialId);
  }

  @Put('doctors/:id/credentials/:credentialId/proof')
  @UseInterceptors(
    FileInterceptor('proof', {
      limits: { fileSize: PROOF_MAX_BYTES, files: 1 },
    }),
  )
  setProof(
    @Param('id', ParseIntPipe) id: number,
    @Param('credentialId', ParseIntPipe) credentialId: number,
    @UploadedFile() file?: { buffer: Buffer },
  ) {
    return this.admin.setProof(id, credentialId, file);
  }

  @Get('doctors/:id/credentials/:credentialId/proof')
  @Header('X-Content-Type-Options', 'nosniff')
  async proof(
    @Param('id', ParseIntPipe) id: number,
    @Param('credentialId', ParseIntPipe) credentialId: number,
  ) {
    const file = await this.admin.proof(id, credentialId);
    return new StreamableFile(file.proof, {
      type: file.proofType,
      disposition: 'attachment',
    });
  }

  @Delete('doctors/:id/credentials/:credentialId/proof')
  removeProof(
    @Param('id', ParseIntPipe) id: number,
    @Param('credentialId', ParseIntPipe) credentialId: number,
  ) {
    return this.admin.removeProof(id, credentialId);
  }
}
