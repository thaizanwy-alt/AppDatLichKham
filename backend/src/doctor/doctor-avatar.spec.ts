import { offline, mockQuery } from '../../test/offline';
import { NotFoundException, StreamableFile } from '@nestjs/common';

import { DoctorAvatarController } from './doctor-avatar.controller';

describe('public demo doctor avatars', () => {
  const query = mockQuery();
  const controller = new DoctorAvatarController(
    Object.assign(offline(), { query }),
  );
  beforeEach(() => query.mockReset());
  it('rejects arbitrary filenames before querying storage', async () => {
    await expect(controller.read(1, '../private.png')).rejects.toBeInstanceOf(
      NotFoundException,
    );
    expect(query).not.toHaveBeenCalled();
  });
  it('requires the exact profile reference, including active doctor ownership', async () => {
    query.mockResolvedValue([]);
    await expect(controller.read(2, 'bs-an.png')).rejects.toBeInstanceOf(
      NotFoundException,
    );
    expect(query.mock.calls[0][1]).toEqual([2, '/doctor/2/avatar/bs-an.png']);
    expect(query.mock.calls[0][0]).toContain('archivedAt');
  });
  it('serves the allowlisted synthetic asset when the stored reference matches', async () => {
    query.mockResolvedValue([{ id: 1 }]);
    const response = await controller.read(1, 'bs-an.png');
    expect(response).toBeInstanceOf(StreamableFile);
    expect(response.getHeaders().type).toBe('image/png');
  });
});
