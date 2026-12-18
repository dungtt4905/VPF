import { test } from 'node:test';
import assert from 'node:assert/strict';
import { REQUIRED_ENV, assertRequiredEnv, loadEnvIfPresent } from './env';

test('D3-5: thiếu file .env thì bỏ qua, không lỗi', () => {
  assert.doesNotThrow(() => loadEnvIfPresent('khong-ton-tai.env'));
});

test('D3-5: báo một lần mọi biến thiếu hoặc rỗng', () => {
  const env = Object.fromEntries(REQUIRED_ENV.map((n) => [n, 'x']));
  assert.doesNotThrow(() => assertRequiredEnv(env));

  delete env['DATABASE_URL'];
  env['JWT_SECRET'] = '   ';
  assert.throws(() => assertRequiredEnv(env), /DATABASE_URL, JWT_SECRET$/);
});
