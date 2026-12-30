import { impact } from '../handover/care.service';
import { serial } from '../leave/common';
import { phaseSql } from '../visits/workflow';
import {
  BadRequestException,
  ConflictException,
  HttpException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { DataSource, EntityManager } from 'typeorm';
import { AccountEntity } from '../auth/account.entity';
import { hashPassword } from '../auth/password';
import { normalizeProof } from './credential-proof';
import { DoctorEntity } from '../doctor/entities/doctor.entity';
import { CreateDoctorDto } from '../doctor/dto/create-doctor.dto';
import {
  AdminAppointmentsQuery,
  AdminCreateDoctorDto,
  AdminDoctorProfileDto,
  AdminPatientsQuery,
  AdminUpdateDoctorDto,
  DoctorCredentialDto,
} from './admin.dto';
import { vnToday } from '../doctor/clinic-policy';

export class AdminError extends HttpException {}

const doctorFields = `d.id,d.name,d.specialty,d.experience,d.description,d.avatar,
  to_char(d."dateOfBirth",'YYYY-MM-DD') AS "dateOfBirth",d.gender,d.phone,d.address,d.email,
  to_jsonb(d)->>'archivedAt' AS "archivedAt",a.login,COALESCE(a.active,false) AS active`;
const accountJoin = `LEFT JOIN auth_account a ON a."doctorId"=d.id AND a.role='DOCTOR'`;
const credentialFields = `id,kind,title,issuer,to_char("issuedOn",'YYYY-MM-DD') AS "issuedOn","isPublic"`;
const appointmentFields = `a.id,(SELECT json_build_object('version',v.version,'issued',v.issued,'first',f.issued,'author',v.author,'status',d.status) FROM current_visit_result v JOIN visit_result_version f ON f.booking=v.booking AND f.version=1 JOIN visit_result_document d ON d.booking=v.booking AND d.version=v.version WHERE v.booking=a.id) AS "resultMeta",a."patientId",a."doctorId",p.name AS "patientName",
  COALESCE(d.name,a."doctorName") AS "doctorName",
  to_char(a."apTime",'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS "apTime",a.care,COALESCE((SELECT origin FROM cancel_source WHERE id=a.id),(SELECT 'DOCTOR' FROM appointment_event e WHERE a."confirmCondition"=-2 AND e."appointmentId"=a.id AND e."fromRevision"=a.revision-1 AND e.action='CLINIC_CANCEL' AND e.actor IS NOT NULL LIMIT 1)) AS "cancelSource",a."confirmCondition",${phaseSql} AS "workflowStatus"`;
const appointmentJoins = `LEFT JOIN patient p ON p.id=a."patientId" LEFT JOIN doctor d ON d.id=a."doctorId"`;
const patientFields = `p.id,p.name,to_char(p."birthDate",'YYYY-MM-DD') AS "birthDate",
  p.gender,p.phone,p.email,CASE WHEN ac.id IS NULL THEN 'UNLINKED' WHEN ac.active THEN 'ACTIVE' ELSE 'LOCKED' END AS "accountStatus"`;
const patientJoin = `LEFT JOIN auth_account ac ON ac."patientId"=p.id AND ac.role='PATIENT'`;
const pageSize = 50;

// Same Vietnamese letter families used by the Flutter directory.
const accented =
  'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ';
const plain =
  'a'.repeat(17) +
  'e'.repeat(11) +
  'i'.repeat(5) +
  'o'.repeat(17) +
  'u'.repeat(11) +
  'y'.repeat(5) +
  'd';

type Identifier = { id: number };
type Archived = { archived: string | null };
type AccountPatient = Identifier & {
  name: string;
  birthDate: string | null;
  gender: string | null;
  phone: string | null;
  email: string | null;
  accountStatus: 'UNLINKED' | 'ACTIVE' | 'LOCKED';
};
type AccountDoctor = Identifier & {
  name: string;
  specialty: string | null;
  experience: number | null;
  description: string | null;
  avatar: string | null;
  dateOfBirth: string | null;
  gender: string | null;
  phone: string | null;
  address: string | null;
  email: string | null;
  archivedAt: string | null;
  login: string | null;
  active: boolean;
};
type CalendarItem = Identifier & {
  apTime: string;
  confirmCondition: number | null;
};
type AppointmentItem = CalendarItem & {
  patientId: number | null;
  doctorId: number | null;
  patientName: string | null;
  doctorName: string | null;
  address?: string | null;
};
type Qualification = Identifier & {
  kind: string;
  title: string;
  issuer: string | null;
  issuedOn: string | null;
  isPublic: boolean;
  hasProof?: boolean;
};
type Dashboard = {
  doctors: number;
  patients: number;
  appointments: number;
  statuses: { status: number | null; count: number }[];
};
@Injectable()
export class AdminService {
  constructor(private readonly db: DataSource) {}

  // Đếm theo khoảng ngày tại phòng khám để số tổng quan khớp ngày trên bộ lọc.
  async summary(date = vnToday()) {
    const [totals] = await this.db.query<Dashboard[]>(
      `SELECT
      (SELECT count(*)::int FROM doctor d WHERE to_jsonb(d)->>'archivedAt' IS NULL) AS doctors,
      (SELECT count(*)::int FROM patient) AS patients,
      (SELECT count(*)::int FROM appointment WHERE "apTime" >= $1::date
        AND "apTime" < $1::date + 1) AS appointments,
      COALESCE((SELECT json_agg(s ORDER BY s.status) FROM (
        SELECT ${phaseSql} AS status,count(*)::int AS count FROM appointment a
        WHERE "apTime" >= $1::date AND "apTime" < $1::date + 1 GROUP BY 1
      ) s),'[]'::json) AS statuses`,
      [date],
    );
    return { date, ...totals };
  }

  // Chuẩn hóa tên tiếng Việt trong truy vấn và lấy dư một dòng để biết còn trang sau.
  async patients(query: AdminPatientsQuery) {
    const q = (query.q ?? '')
      .trim()
      .toLowerCase()
      .normalize('NFC')
      .replace(/\s+/g, ' ');
    const rows = await this.db.query<AccountPatient[]>(
      `SELECT ${patientFields} FROM patient p ${patientJoin}
      WHERE $1='' OR strpos(translate(lower(normalize(p.name, NFC)),$2,$3),translate($1,$2,$3)) > 0
        OR p.id::text=regexp_replace($1,'^bn[[:space:]-]*','')
      ORDER BY p.name,p.id LIMIT $4 OFFSET $5`,
      [q, accented, plain, pageSize + 1, query.offset ?? 0],
    );
    return { rows: rows.slice(0, pageSize), hasMore: rows.length > pageSize };
  }

  async patient(id: number) {
    const [row] = await this.db.query<AccountPatient[]>(
      `SELECT ${patientFields} FROM patient p ${patientJoin} WHERE p.id=$1`,
      [id],
    );
    if (!row) throw new NotFoundException();
    return row;
  }

  // Lọc và phân trang ở máy chủ, chỉ lấy dữ liệu phục vụ quản lý lịch.
  async appointments(query: AdminAppointmentsQuery) {
    const rows = await this.db.query<AppointmentItem[]>(
      `SELECT ${appointmentFields} FROM appointment a ${appointmentJoins}
      WHERE ($1::date IS NULL OR (a."apTime">=$1::date AND a."apTime"<$1::date+1))
      AND ($2::int IS NULL OR a."doctorId"=$2) AND ($3::int IS NULL OR ${phaseSql}=$3)
      ORDER BY a."apTime" DESC,a.id DESC LIMIT $4 OFFSET $5`,
      [
        query.date ?? null,
        query.doctorId ?? null,
        query.status ?? null,
        pageSize + 1,
        query.offset ?? 0,
      ],
    );
    return { rows: rows.slice(0, pageSize), hasMore: rows.length > pageSize };
  }

  // Tra cứu theo mã cho quản trị viên, không cấp quyền mở hồ sơ chuyên môn.
  async appointment(id: number) {
    const [row] = await this.db.query<AppointmentItem[]>(
      `SELECT ${appointmentFields},a.address,
      (SELECT e.reason FROM appointment_event e WHERE e."appointmentId"=a.id AND e.action IN ('CLINIC_CANCEL','CANCELLED','REJECTED') AND e.reason IS NOT NULL AND btrim(e.reason)<>'' ORDER BY e.id DESC LIMIT 1) AS "cancelReason"
      FROM appointment a ${appointmentJoins}
      WHERE a.id=$1`,
      [id],
    );
    if (!row) throw new NotFoundException();
    return row;
  }

  async doctors() {
    return this.db.query<AccountDoctor[]>(
      `SELECT ${doctorFields} FROM doctor d ${accountJoin} ORDER BY d.name,d.id`,
    );
  }

  async doctor(id: number) {
    const [row] = await this.db.query<AccountDoctor[]>(
      `SELECT ${doctorFields} FROM doctor d ${accountJoin} WHERE d.id=$1`,
      [id],
    );
    if (!row) throw new NotFoundException();
    return row;
  }

  private async lockManagement(manager: EntityManager) {
    await manager.query(serial);
    await manager.query(
      "SELECT pg_advisory_xact_lock(hashtext('smart-healthcare-doctor-management'))",
    );
  }

  private normalize(input: Partial<AdminDoctorProfileDto>) {
    const { dateOfBirth, ...rest } = input;
    const data: Partial<CreateDoctorDto> = rest;
    if (data.name !== undefined) {
      if (typeof data.name !== 'string' || !data.name.trim())
        throw new BadRequestException();
      data.name = data.name.trim().normalize('NFC');
    }
    if (typeof data.phone === 'string') data.phone = data.phone.trim();
    if (typeof data.email === 'string')
      data.email = data.email.trim().toLowerCase();
    if (typeof data.avatar === 'string' && data.avatar.trim()) {
      let url: URL;
      try {
        url = new URL(data.avatar.trim());
      } catch {
        throw new BadRequestException();
      }
      if (
        !['http:', 'https:'].includes(url.protocol) ||
        url.username ||
        url.password
      )
        throw new BadRequestException();
      data.avatar = data.avatar.trim();
    }
    if (dateOfBirth !== undefined) {
      if (dateOfBirth === null) {
        Object.assign(data, { dateOfBirth: null });
      } else {
        const [year, month, day] = dateOfBirth.split('-').map(Number);
        const date = new Date(0);
        date.setFullYear(year, month - 1, day);
        date.setHours(0, 0, 0, 0);
        data.dateOfBirth = date;
      }
    }
    return data;
  }

  private async checkContact(
    manager: EntityManager,
    data: Partial<CreateDoctorDto>,
    id?: number,
  ) {
    const [row] = await manager.query<Identifier[]>(
      `SELECT id FROM doctor
      WHERE ($1::int IS NULL OR id<>$1) AND
        (($2::text IS NOT NULL AND btrim(phone)=$2)
         OR ($3::text IS NOT NULL AND lower(btrim(email))=$3)) LIMIT 1`,
      [id ?? null, data.phone || null, data.email || null],
    );
    if (row) throw new ConflictException('Contact already assigned');
  }

  // Tạo hồ sơ và tài khoản trong giao dịch để không để lại bác sĩ thiếu tài khoản.
  async createDoctor(dto: AdminCreateDoctorDto) {
    const { login, password, ...profile } = dto;
    const data = this.normalize(profile);
    if (!data.specialty?.trim())
      throw new BadRequestException('Specialty required');
    const passwordHash = await hashPassword(password);
    let doctorId: number;
    try {
      doctorId = await this.db.transaction(async (manager) => {
        await this.lockManagement(manager);
        await this.checkContact(manager, data);
        const doctor = await manager.save(DoctorEntity, data);
        await manager.insert(AccountEntity, {
          login: login.toLowerCase(),
          passwordHash,
          role: 'DOCTOR',
          active: true,
          doctorId: doctor.id,
        });
        return doctor.id;
      });
    } catch (error) {
      if ((error as { code?: string })?.code === '23505')
        throw new ConflictException('Identifier unavailable');
      throw error;
    }
    return this.doctor(doctorId);
  }

  // Khóa và kiểm hồ sơ còn có thể sửa trước khi thay thông tin liên hệ, chuyên môn.
  async updateDoctor(id: number, dto: AdminUpdateDoctorDto) {
    const data = this.normalize(dto);
    if (!Object.keys(data).length) throw new BadRequestException();
    await this.db.transaction(async (manager) => {
      await this.lockManagement(manager);
      await this.lockEditableDoctor(manager, id);
      await this.checkContact(manager, data, id);
      await manager.update(DoctorEntity, id, data);
    });
    return this.doctor(id);
  }

  private async lockEditableDoctor(manager: EntityManager, id: number) {
    const [doctor] = await manager.query<Archived[]>(
      `SELECT to_jsonb(d)->>'archivedAt' AS archived FROM doctor d WHERE id=$1 FOR NO KEY UPDATE`,
      [id],
    );
    if (!doctor) throw new NotFoundException();
    if (doctor.archived) throw new ConflictException('Doctor archived');
  }

  private async doctorAccount(manager: EntityManager, id: number) {
    await this.lockEditableDoctor(manager, id);
    const [account] = await manager.query<Identifier[]>(
      `SELECT id FROM auth_account WHERE "doctorId"=$1 AND role='DOCTOR' FOR UPDATE`,
      [id],
    );
    return account;
  }

  // Tách khóa đăng nhập thông thường khỏi điều phối khẩn cấp khi còn lượt dở.
  async setDoctorActive(id: number, active: boolean) {
    await this.db.transaction(async (manager) => {
      await this.lockManagement(manager);
      const account = await this.doctorAccount(manager, id);
      if (!account) throw new NotFoundException();
      if (!active) {
        const rows = await impact(manager, id);
        if (rows.length)
          throw new ConflictException({ message: 'Còn lịch cần xử lý', rows });
      }
      await manager.update(AccountEntity, account.id, { active });
    });
    return this.doctor(id);
  }

  private async schemaReady(manager = this.db.manager) {
    const [state] = await manager.query<{ ready: boolean }[]>(
      "SELECT to_regclass('public.doctor_credential') IS NOT NULL AS ready",
    );
    return state.ready === true;
  }

  private async requireSchema(manager?: EntityManager) {
    if (!(await this.schemaReady(manager))) {
      throw new AdminError(
        {
          code: 'ADMIN_SCHEMA_PENDING',
          message: 'Chức năng này cần migration Admin đã duyệt.',
        },
        503,
      );
    }
  }

  // Chặn lưu trữ khi còn lịch liên quan và giữ liên kết với các lượt đã khám.
  async archiveDoctor(id: number) {
    await this.db.transaction(async (manager) => {
      await this.requireSchema(manager);
      await this.lockManagement(manager);
      const account = await this.doctorAccount(manager, id);
      const appointments = await manager.query<CalendarItem[]>(
        `SELECT id,to_char("apTime",'YYYY-MM-DD"T"HH24:MI:SS')||'+07:00' AS "apTime","confirmCondition"
        FROM appointment WHERE "doctorId"=$1 AND "confirmCondition" IN (0,1,4)
          AND "apTime" + interval '15 minutes' > (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')
        ORDER BY "apTime",id`,
        [id],
      );
      if (appointments.length)
        throw new AdminError(
          {
            code: 'DOCTOR_HAS_UPCOMING_APPOINTMENTS',
            message: 'Bác sĩ còn lịch cần xử lý.',
            appointments,
          },
          409,
        );
      if ((await impact(manager, id)).length)
        throw new ConflictException('Còn lịch cần xử lý');
      if (account)
        await manager.update(AccountEntity, account.id, { active: false });
      await manager.query(
        'UPDATE doctor SET "archivedAt"=CURRENT_TIMESTAMP WHERE id=$1',
        [id],
      );
    });
    return { archived: true };
  }

  async credentials(doctorId: number) {
    await this.requireSchema();
    await this.doctor(doctorId);
    return this.db.query<Qualification[]>(
      `SELECT ${credentialFields},("proofType" IS NOT NULL) AS "hasProof"
      FROM doctor_credential WHERE "doctorId"=$1 ORDER BY id DESC`,
      [doctorId],
    );
  }

  // Chỉ chiếu trường được công khai, không đưa tệp minh chứng sang danh mục bệnh nhân.
  async publicCredentials(doctorId: number) {
    if (!(await this.schemaReady())) return [];
    return this.db.query<Qualification[]>(
      `SELECT ${credentialFields} FROM doctor_credential c
      WHERE c."doctorId"=$1 AND c."isPublic"
      AND EXISTS(SELECT 1 FROM doctor d JOIN auth_account a ON a."doctorId"=d.id
        WHERE d.id=c."doctorId" AND d."archivedAt" IS NULL AND a.active AND a.role='DOCTOR')
      ORDER BY c.id DESC`,
      [doctorId],
    );
  }

  // Lock the same doctor row as archiveDoctor until the credential write commits.
  // Kiểm trạng thái bác sĩ trong giao dịch trước khi sửa chứng chỉ hoặc tệp.
  private writeCredential(
    doctorId: number,
    statement: string,
    parameters: unknown[],
  ) {
    return this.db.transaction(async (manager) => {
      await this.requireSchema(manager);
      await this.lockEditableDoctor(manager, doctorId);
      const [row] = await manager.query<Identifier[]>(statement, [
        doctorId,
        ...parameters,
      ]);
      if (!row) throw new NotFoundException();
      return row;
    });
  }

  async createCredential(doctorId: number, dto: DoctorCredentialDto) {
    return this.writeCredential(
      doctorId,
      `INSERT INTO doctor_credential ("doctorId",kind,title,issuer,"issuedOn","isPublic")
      VALUES ($1,$2,$3,$4,$5,$6) RETURNING id`,
      [
        dto.kind,
        dto.title.trim(),
        dto.issuer?.trim() || null,
        dto.issuedOn ?? null,
        dto.isPublic,
      ],
    );
  }

  async updateCredential(
    doctorId: number,
    id: number,
    dto: DoctorCredentialDto,
  ) {
    await this.writeCredential(
      doctorId,
      `WITH updated AS (
      UPDATE doctor_credential SET kind=$3,title=$4,issuer=$5,"issuedOn"=$6,"isPublic"=$7
      WHERE "doctorId"=$1 AND id=$2 RETURNING id) SELECT id FROM updated`,
      [
        id,
        dto.kind,
        dto.title.trim(),
        dto.issuer?.trim() || null,
        dto.issuedOn ?? null,
        dto.isPublic,
      ],
    );
    return { updated: true };
  }

  async deleteCredential(doctorId: number, id: number) {
    await this.writeCredential(
      doctorId,
      `WITH removed AS (DELETE FROM doctor_credential
      WHERE "doctorId"=$1 AND id=$2 RETURNING id) SELECT id FROM removed`,
      [id],
    );
    return { removed: true };
  }

  // Xác minh tệp thật trước khi thay minh chứng thuộc cặp bác sĩ và chứng chỉ.
  async setProof(doctorId: number, id: number, file?: { buffer: Buffer }) {
    const proof = await normalizeProof(file?.buffer);
    await this.writeCredential(
      doctorId,
      `WITH updated AS (UPDATE doctor_credential SET proof=$3,"proofType"=$4
      WHERE "doctorId"=$1 AND id=$2 RETURNING id) SELECT id FROM updated`,
      [id, proof.bytes, proof.contentType],
    );
    return { uploaded: true };
  }

  // Dùng cả hai mã khi tìm tệp riêng để tránh lẫn chứng chỉ giữa bác sĩ.
  async proof(doctorId: number, id: number) {
    await this.requireSchema();
    const [row] = await this.db.query<
      { proof: Buffer | null; proofType: string | null }[]
    >(
      `SELECT proof,"proofType" FROM doctor_credential
      WHERE "doctorId"=$1 AND id=$2 AND proof IS NOT NULL`,
      [doctorId, id],
    );
    if (!row) throw new NotFoundException();
    return row as { proof: Buffer; proofType: string };
  }

  // Gỡ minh chứng độc lập với thao tác xóa thông tin chứng chỉ.
  async removeProof(doctorId: number, id: number) {
    await this.writeCredential(
      doctorId,
      `WITH updated AS (UPDATE doctor_credential SET proof=NULL,"proofType"=NULL
      WHERE "doctorId"=$1 AND id=$2 RETURNING id) SELECT id FROM updated`,
      [id],
    );
    return { removed: true };
  }
}
