import { demoTransport } from '../auth/demo-transport';
export const groqSummaryModel = 'openai/gpt-oss-20b';

export function summaryPolicy(
  database: unknown,
  env: NodeJS.ProcessEnv = process.env,
) {
  const off = { mode: 'UNAVAILABLE', sampleMode: 'UNAVAILABLE' } as const;
  const local = { mode: 'MOCK', sampleMode: 'UNAVAILABLE' } as const;
  if (
    typeof database !== 'string' ||
    !demoTransport(database, env) ||
    database !== env.SMART_HEALTHCARE_TEST_DATABASE ||
    env.NODE_ENV === 'production'
  )
    return off;
  const mode = env.AI_TEXT_SUMMARY_MODE;
  const test = /^smart_healthcare_auth_test_\d{8}_\d{6}$/.test(database);
  if (mode === 'mock' && (test || database === 'smart_healthcare_demo_v2'))
    return local;
  if (!test || (mode !== 'groq' && mode !== 'gemini')) return off;
  // Free text never enters the outbound path. Only a fixed catalog can leave QA.
  if (
    env.DB_NAME !== database ||
    env.AI_TEXT_EXTERNAL_ENABLED !== '1' ||
    database !== env.AI_TEXT_SAMPLE_DATABASE
  )
    return off;
  const sampleMode = mode === 'groq' ? 'GROQ' : 'GEMINI';
  const model = sampleMode === 'GROQ' ? groqSummaryModel : env.GEMINI_MODEL;
  if (
    !model ||
    (sampleMode === 'GEMINI' && !/^gemini-[a-z0-9.-]{1,65}$/.test(model)) ||
    !env[sampleMode + '_API_KEY']?.trim() ||
    !env['AI_TEXT_' + sampleMode + '_DEMO_PATIENT_IDS']?.trim()
  )
    return off;
  return { mode: 'MOCK', sampleMode, model } as const;
}

export function summaryTimeout(value = process.env.AI_TEXT_SUMMARY_TIMEOUT_MS) {
  const ms = Number(value);
  return Number.isInteger(ms) && ms >= 1000 && ms <= 15000 ? ms : 8500;
}
