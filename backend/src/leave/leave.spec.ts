import { suitable, holdMinutes } from './reassignment.service';
describe('coordination policy', () => {
  it('same doctor only on another day', () => {
    expect(suitable(1, null, 'a', 1, null, 'b')).toBe(true);
    expect(suitable(1, 'Da', 'a', 1, 'Da', 'a')).toBe(false);
  });
  it('requires explicit matched specialty for another doctor', () => {
    for (const field of ['Chưa cập nhật', 'N/A', '-', null, 'Khác'])
      expect(suitable(1, field, 'a', 2, field, 'b')).toBe(false);
    expect(suitable(1, 'Da liễu', 'a', 2, 'da liễu ', 'a')).toBe(true);
    expect(suitable(1, 'Nội', 'a', 2, 'Nội tổng hợp', 'a')).toBe(false);
  });
  it('bounds duration', () => {
    for (const n of ['0', '-1', '0.1', '1441'])
      expect(() => holdMinutes(n)).toThrow();
    expect(holdMinutes('30')).toBe(30);
  });
});
