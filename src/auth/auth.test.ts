import 'reflect-metadata';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { JwtService } from '@nestjs/jwt';
import * as bcrypt from 'bcrypt';
import { AuthService } from './auth.service';
import { JwtAuthGuard } from './jwt-auth.guard';

const ACCESS_SECRET = 'access-secret-for-test';
const REFRESH_SECRET = 'refresh-secret-for-test';

async function setup() {
  process.env.JWT_SECRET = ACCESS_SECRET;
  process.env.JWT_REFRESH_SECRET = REFRESH_SECRET;
  const user = { id: 'u1', email: 'a@b.c', name: 'A', avatarUrl: null, deletedAt: null, passwordHash: await bcrypt.hash('secret1', 4) };
  const prisma: any = { user: { findUnique: async () => user } };
  const jwt = new JwtService({ secret: ACCESS_SECRET });
  const service = new AuthService(prisma, jwt);
  const guard = new JwtAuthGuard(jwt);
  const ctx = (token: string): any => ({ switchToHttp: () => ({ getRequest: () => ({ headers: { authorization: `Bearer ${token}` } }) }) });
  return { service, guard, ctx, jwt };
}

test('5-4: access token vào được guard, refresh token thì không (kể cả khi ký cùng secret)', async () => {
  const { service, guard, ctx, jwt } = await setup();
  const { accessToken, refreshToken } = await service.login({ email: 'a@b.c', password: 'secret1' } as any);

  assert.equal(await guard.canActivate(ctx(accessToken)), true);
  await assert.rejects(guard.canActivate(ctx(refreshToken))); // khác secret

  const sameSecretRefresh = await jwt.signAsync({ sub: 'u1', email: 'a@b.c', type: 'refresh' }); // mô phỏng cấu hình trùng secret
  await assert.rejects(guard.canActivate(ctx(sameSecretRefresh)));
});

test('5-4: refresh nhận refresh token hợp lệ, từ chối token thiếu hoặc sai type', async () => {
  const { service, jwt } = await setup();
  const { refreshToken } = await service.login({ email: 'a@b.c', password: 'secret1' } as any);
  assert.ok((await service.refresh(refreshToken)).accessToken);

  const sign = (payload: object) => jwt.signAsync(payload, { secret: REFRESH_SECRET });
  await assert.rejects(service.refresh(await sign({ sub: 'u1', email: 'a@b.c' }))); // token cũ không có type
  await assert.rejects(service.refresh(await sign({ sub: 'u1', email: 'a@b.c', type: 'access' })));
});

test('5-4: khởi động báo lỗi nếu hai secret trùng nhau', async () => {
  const { jwt } = await setup();
  process.env.JWT_REFRESH_SECRET = ACCESS_SECRET;
  assert.throws(() => new AuthService({} as any, jwt), /must differ/);
});
