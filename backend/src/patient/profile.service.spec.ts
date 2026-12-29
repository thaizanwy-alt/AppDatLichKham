import { PatientEntity } from './entities/patient.entity';
import { offline } from '../../test/offline';
import { plainToInstance } from 'class-transformer';
import { PatientService } from './patient.service';
import { UpdatePatientDto } from './dto/update-patient.dto';
import { validate } from 'class-validator';
import { profileIssues } from './profile.rules';
import { RegisterDto } from '../auth/auth.dto';
describe('Patient profile PATCH supplied values', () => {
  it('checks Vietnamese character limits after normalization, not on composing/decomposed code units', async () => {
    const name = 'ế'.repeat(100).normalize('NFD');
    const registration = plainToInstance(RegisterDto, {
      name,
      phone: '0900000000',
      password: 'synthetic-e\u0301-password',
    });
    expect(registration.name).toBe(name.normalize('NFC'));
    expect(registration.password).toBe('synthetic-e\u0301-password');
    expect(await validate(registration)).toEqual([]);
    expect(await validate(plainToInstance(UpdatePatientDto, { name }))).toEqual(
      [],
    );
    expect(profileIssues({ name }, new Date(), false)).toEqual([]);
    expect(
      profileIssues({ name: 'ế'.repeat(101) }, new Date(), false).map(
        (f) => f.field,
      ),
    ).toEqual(['name']);
  });
  it('does not clear omitted DTO fields and derives age instead of trusting client data', async () => {
    const original = {
      id: 731,
      name: 'Nguyễn Thị Tổng Hợp',
      birthDate: new Date('2000-01-02T00:00:00'),
      gender: 'female',
      phone: '0900000000',
      address: 'Địa chỉ tổng hợp',
      cccd: null,
      hasBhyt: true,
      bhyt: '1234567890',
    };
    let changes: Partial<PatientEntity> = {};
    const manager = {
      findOne: jest.fn(() => Promise.resolve(original)),
      update: jest.fn(
        (_entity: unknown, _where: unknown, patch: Partial<PatientEntity>) => {
          changes = patch;
          return Promise.resolve();
        },
      ),
    };
    const repo = offline().getRepository(PatientEntity);
    Object.assign(repo.manager, {
      transaction: (fn: (m: typeof manager) => Promise<unknown>) => fn(manager),
    });
    Object.assign(repo, {
      findOne: () => Promise.resolve({ ...original, ...changes }),
    });
    const service = new PatientService(repo);
    const dto = plainToInstance(UpdatePatientDto, { hasBhyt: false });
    const result = await service.updatePatient(731, dto);
    expect(changes).not.toHaveProperty('name');
    expect(changes).not.toHaveProperty('birthDate');
    expect(changes).not.toHaveProperty('phone');
    expect(result.name).toBe(original.name);
    expect(result.birthDate).toBe('2000-01-02');
    expect(result.hasBhyt).toBe(false);
    expect(result.bhyt).toBeNull();
    expect(result.bookingReadiness.complete).toBe(true);
  });
});
