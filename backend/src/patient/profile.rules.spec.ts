import {
  PROFILE_POLICY,
  bookingReadiness,
  birthDay,
  profileAge,
  profileIssues,
  normalizedText,
} from './profile.rules';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
const valid = {
  name: 'Nguyễn Thị Tổng Hợp',
  birthDate: '2000-10-26',
  gender: 'female',
  phone: '0900000000',
  address: 'Địa chỉ tổng hợp',
  hasBhyt: null,
  cccd: null,
  bhyt: null,
};
const now = new Date('2026-10-25T10:00:00Z');
describe('Patient profile contract', () => {
  it('exports the same policy fixture used by Dart', () =>
    expect(
      JSON.parse(
        readFileSync(
          resolve('../frontend/test/fixtures/profile_policy.json'),
          'utf8',
        ),
      ),
    ).toEqual(PROFILE_POLICY));
  it('keeps unreported insurance distinct and allows booking without a card', () => {
    expect(bookingReadiness(valid, now).complete).toBe(true);
    expect(bookingReadiness({ ...valid, hasBhyt: false }, now).complete).toBe(
      true,
    );
  });
  it('requires card only when insurance is declared yes', () => {
    expect(
      profileIssues({ ...valid, hasBhyt: true }, now).map((f) => f.field),
    ).toEqual(['bhyt']);
    expect(
      profileIssues({ ...valid, hasBhyt: true, bhyt: '1234567890' }, now),
    ).toEqual([]);
  });
  it('lists precise missing fields without echoing their values', () => {
    const fields = bookingReadiness({ name: 'Nguyễn Tổng Hợp' }, now).fields;
    expect(fields.map((f) => f.field)).toEqual([
      'birthDate',
      'gender',
      'phone',
      'address',
    ]);
    expect(JSON.stringify(fields)).not.toContain('Nguyễn');
  });
  it('derives age by Vietnam calendar birthday and preserves missing DOB', () => {
    expect(profileAge(valid.birthDate, now)).toBe(25);
    expect(profileAge(valid.birthDate, new Date('2026-10-26T00:00:00Z'))).toBe(
      26,
    );
    expect(profileAge(null, now)).toBeNull();
    expect(profileAge('2030-01-01', now)).toBeNull();
    expect(birthDay('2026-02-30')).toBeNull();
  });
  it.each([
    'Tiếng Việt',
    'Đường Lê Lợi',
    'Nguyễn Thị Tổng Hợp'.normalize('NFD'),
  ])('accepts accented/composed text %s', (name) => {
    expect(profileIssues({ ...valid, name }, now)).toEqual([]);
    expect(normalizedText(name)).toBe(name.normalize('NFC'));
  });
  it('rejects malformed optional CCCD without requiring one for children', () => {
    expect(
      profileIssues({ ...valid, birthDate: '2020-01-01', cccd: null }, now),
    ).toEqual([]);
    expect(
      profileIssues({ ...valid, cccd: 'not an id' }, now).map((f) => f.field),
    ).toEqual(['cccd']);
  });
  it('rejects blank/numeric names, invalid phone/address/calendar/gender', () => {
    for (const patch of [
      { name: '1234' },
      { phone: 'letters' },
      { address: 'a' },
      { birthDate: '2026-02-30' },
      { gender: 'not-gender' },
    ])
      expect(profileIssues({ ...valid, ...patch }, now).length).toBeGreaterThan(
        0,
      );
  });
});
