import { AiInference } from '../ai/ai-inference';
import { getDatabaseConnectionOptions } from './database.config';

describe('isolated database and mock policy', () => {
  const original = process.env;
  const database = 'smart_healthcare_auth_test_20261224_170100';
  beforeEach(() => {
    process.env = {
      ...original,
      DB_NAME: database,
      API_HOST: '127.0.0.1',
      SMART_HEALTHCARE_TEST_DATABASE: database,
      AI_TEXT_SUMMARY_MODE: 'mock',
    };
  });
  afterEach(() => {
    process.env = original;
  });
  it.each(['dacn_db', '', 'postgres', 'template1'])(
    'blocks %s before connecting',
    (name) => {
      process.env.DB_NAME = name;
      expect(() => getDatabaseConnectionOptions()).toThrow('DB_NAME');
    },
  );
  it('does not load a missing DB_NAME from disk', () => {
    delete process.env.DB_NAME;
    expect(() => getDatabaseConnectionOptions()).toThrow('DB_NAME');
  });
  it('requires explicit local opt-in and rejects production, cross-database and exposed transports', () => {
    const ai = new AiInference();
    expect(ai.symptomSummaryMode(database)).toBe('MOCK');
    expect(ai.symptomSummaryMode('dacn_db')).toBe('UNAVAILABLE');
    process.env.NODE_ENV = 'production';
    expect(ai.symptomSummaryMode(database)).toBe('UNAVAILABLE');
    process.env.NODE_ENV = 'test';
    process.env.API_HOST = '0.0.0.0';
    expect(ai.symptomSummaryMode(database)).toBe('UNAVAILABLE');
    process.env.API_HOST = '127.0.0.1';
    delete process.env.AI_TEXT_SUMMARY_MODE;
    expect(() =>
      ai.previewSymptomSummary({ symptoms: 'Ho' }, database),
    ).toThrow();
  });
});
