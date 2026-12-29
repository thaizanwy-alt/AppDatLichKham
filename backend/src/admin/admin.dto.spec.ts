import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { AdminAppointmentsQuery } from './admin.dto';

describe('admin appointment dashboard filters', () => {
  it('accepts closed care and the other projected phases', async () => {
    for (const status of [-2, -1, 0, 1, 2, 3, 4, 5, 6, 7]) {
      const dto = plainToInstance(AdminAppointmentsQuery, {
        status: String(status),
      });
      expect(await validate(dto)).toEqual([]);
      expect(dto.status).toBe(status);
    }
  });

  it('still rejects unknown phases', async () => {
    for (const status of ['8', '-3', '1.5', 'invalid']) {
      const dto = plainToInstance(AdminAppointmentsQuery, { status });
      expect(await validate(dto)).toHaveLength(1);
    }
  });
});
