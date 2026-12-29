/** Dedicated synthetic demo only; container ports must be published on loopback. */
// Chỉ cho phép cấu hình container thử khi cả đích dữ liệu và chế độ dịch vụ đều khớp.
export function demoTransport(
  database: unknown,
  env: NodeJS.ProcessEnv = process.env,
) {
  if ((env.API_HOST || '127.0.0.1') === '127.0.0.1') return true;
  if (
    database === 'smart_healthcare_auth_test_20261226_191500' ||
    database === 'smart_healthcare_auth_test_20261228_111501' ||
    database === 'smart_healthcare_auth_test_20261228_111502' ||
    database === 'smart_healthcare_auth_test_20261228_185400' ||
    database === 'smart_healthcare_auth_test_20261228_193555' ||
    database === 'smart_healthcare_auth_test_20261229_032356' ||
    database === 'smart_healthcare_auth_test_20261229_204734'
  ) {
    return (
      env.API_HOST === '0.0.0.0' &&
      env.DB_HOST === 'db' &&
      env.DB_NAME === database &&
      env.SMART_HEALTHCARE_TEST_DATABASE === database &&
      env.SMART_HEALTHCARE_CONTAINER_DEMO === '6b' &&
      env.NODE_ENV === 'test' &&
      env.AI_TEXT_EXTERNAL_ENABLED === '0' &&
      env.AI_TEXT_SUMMARY_MODE === 'mock'
    );
  }
  return (
    database === 'smart_healthcare_demo_v2' &&
    env.DB_NAME === database &&
    env.SMART_HEALTHCARE_TEST_DATABASE === database &&
    env.SMART_HEALTHCARE_CONTAINER_DEMO === '1' &&
    env.AI_TEXT_SUMMARY_MODE === 'mock'
  );
}
