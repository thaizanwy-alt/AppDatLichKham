import { visitAge } from './visit-pdf.service';
import { changed, publicationTime } from './visit.service';
it('counts birthdays in clinic timezone only', () => {
  expect(visitAge('1999-02-01', '2026-01-31T17:00Z')).toBe(27);
  expect(visitAge('1999-02-01', '2026-01-31T16:59Z')).toBe(26);
  expect(visitAge(null)).toBeNull();
});
it('requires clinical differences, not a new explanation', () => {
  const v = {
    observations: 'a',
    instructions: 'b',
    conclusion: 'c',
    explanation: 'd',
  };
  const next = { ...v, explanation: 'e' };
  expect(changed(v, next)).toBe(false);
  for (const k of ['observations', 'conclusion', 'instructions'])
    expect(changed(v, { ...next, [k]: 'new' })).toBe(true);
});

it('rejects an invalid or regressed server clock without inventing a timestamp', () => {
  const previous = new Date('2026-12-28T01:00:00Z');
  expect(() =>
    publicationTime(new Date(previous.getTime() - 1), previous),
  ).toThrow();
  expect(() => publicationTime(new Date(NaN))).toThrow();
  expect(publicationTime(previous, previous)).toBe(previous);
});
