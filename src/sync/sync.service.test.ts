import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SyncService, clampUpdatedAt } from './sync.service';
import { makeFakeDb } from './fake-db';

const NOW = new Date().toISOString();
const cat = (o: Record<string, unknown>) => ({ name: 'x', type: 'EXPENSE', createdAt: NOW, updatedAt: NOW, ...o });

test('6-1: client không tạo được danh mục hệ thống bằng isPredefined', async () => {
  const { db, tables } = makeFakeDb();
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'c1', isPredefined: true, userId: null })] } as any);

  assert.equal(tables['category']![0]!.userId, 'u1');
  assert.notEqual(tables['category']![0]!.isPredefined, true);
});

test('6-1: không ghi đè được danh mục hệ thống đã có', async () => {
  const { db, tables } = makeFakeDb({
    category: [{ id: 'sys', userId: null, isPredefined: true, name: 'Ăn uống', updatedAt: new Date(NOW) }],
  });
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'sys', name: 'hack', updatedAt: '2999-01-01T00:00:00Z' })] } as any);

  assert.equal(tables['category']![0]!.name, 'Ăn uống');
});

test('6-3: updatedAt ở tương lai bị kẹp, lần sửa hợp lệ sau đó vẫn thắng', async () => {
  const { db, tables } = makeFakeDb();
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'c1', name: 'a', updatedAt: '2099-01-01T00:00:00Z' })] } as any);
  assert.ok(tables['category']![0]!.updatedAt.getTime() < Date.now() + 10 * 60_000);

  const later = new Date(Date.now() + 60_000).toISOString(); // sửa hợp lệ, mới hơn bản đã lưu
  await svc.push('u1', { categories: [cat({ id: 'c1', name: 'b', updatedAt: later })] } as any);
  assert.equal(tables['category']![0]!.name, 'b');
});

test('6-3: clampUpdatedAt giữ nguyên giờ hợp lệ, kẹp giờ tương lai và giá trị rác', () => {
  const now = Date.parse('2026-12-18T00:00:00Z');
  assert.equal(clampUpdatedAt('2026-12-17T00:00:00Z', now).toISOString(), '2026-12-17T00:00:00.000Z');
  assert.equal(clampUpdatedAt('2026-12-18T00:04:00Z', now).toISOString(), '2026-12-18T00:04:00.000Z'); // trong sai số 5 phút
  assert.equal(clampUpdatedAt('2099-01-01T00:00:00Z', now).getTime(), now);
  assert.equal(clampUpdatedAt('không phải ngày', now).getTime(), now);
  assert.equal(clampUpdatedAt(undefined, now).getTime(), now);
});

test('6-5: giao dịch không được trỏ tới danh mục của user khác', async () => {
  const { db, tables } = makeFakeDb({ category: [{ id: 'theirs', userId: 'u2', updatedAt: new Date(NOW) }] });
  const svc = new SyncService(db as any);
  await svc.push('u1', { transactions: [{ id: 't1', categoryId: 'theirs', amount: 1, type: 'EXPENSE', updatedAt: NOW }] } as any);

  assert.equal(tables['transaction']?.length ?? 0, 0);
});

test('6-5: giao dịch trỏ được tới danh mục của mình, danh mục hệ thống, và danh mục mới trong cùng lô', async () => {
  const { db, tables } = makeFakeDb({
    category: [
      { id: 'sys', userId: null, isPredefined: true, updatedAt: new Date(NOW) },
      { id: 'mine', userId: 'u1', updatedAt: new Date(NOW) },
    ],
  });
  const svc = new SyncService(db as any);
  const t = (id: string, categoryId: string) => ({ id, categoryId, amount: 1, type: 'EXPENSE', updatedAt: NOW });
  await svc.push('u1', {
    categories: [cat({ id: 'new' })],
    transactions: [t('t1', 'sys'), t('t2', 'mine'), t('t3', 'new')],
  } as any);

  assert.deepEqual(tables['transaction']!.map((r) => r.id).sort(), ['t1', 't2', 't3']);
});

test('6-5: danh mục con không được trỏ tới cha của user khác; cha cùng lô thì được', async () => {
  const { db, tables } = makeFakeDb({ category: [{ id: 'theirs', userId: 'u2', updatedAt: new Date(NOW) }] });
  const svc = new SyncService(db as any);
  await svc.push('u1', {
    categories: [cat({ id: 'bad', parentId: 'theirs' }), cat({ id: 'child', parentId: 'parent' }), cat({ id: 'parent' })],
  } as any);

  assert.deepEqual(tables['category']!.map((r) => r.id).filter((id) => id !== 'theirs').sort(), ['child', 'parent']);
});

test('6-5: liên kết ngân sách không được trỏ tới kế hoạch/hũ của user khác', async () => {
  const { db, tables } = makeFakeDb({
    budgetPlan: [{ id: 'planX', userId: 'u2', updatedAt: new Date(NOW) }],
    budgetJar: [{ id: 'jarX', userId: 'u2', updatedAt: new Date(NOW) }],
  });
  const svc = new SyncService(db as any);
  await svc.push('u1', { budgetCategories: [{ id: 'l1', planId: 'planX', jarId: 'jarX', categoryId: null, updatedAt: NOW }] } as any);

  assert.equal(tables['budgetCategory']?.length ?? 0, 0);
});

test('6-4: push trả danh sách bản ghi bị từ chối kèm lý do', async () => {
  const { db } = makeFakeDb({
    category: [
      { id: 'theirs', userId: 'u2', updatedAt: new Date(NOW) },
      { id: 'mine', userId: 'u1', name: 'new', updatedAt: new Date(NOW) },
    ],
  });
  const svc = new SyncService(db as any);
  const old = new Date(Date.now() - 86_400_000).toISOString();
  const res: any = await svc.push('u1', {
    categories: [cat({ id: 'theirs' }), cat({ id: 'mine', updatedAt: old }), cat({ id: 'ok' }), cat({ id: 'bad', parentId: 'theirs' })],
    transactions: [{ id: 't1', categoryId: 'theirs', amount: 1, type: 'EXPENSE', updatedAt: NOW }],
  } as any);

  assert.equal(res.success, true);
  const got = res.rejected.map((r: any) => `${r.table}:${r.id}:${r.reason}`).sort();
  assert.deepEqual(got, ['category:bad:bad_reference', 'category:mine:older', 'category:theirs:not_owner', 'transaction:t1:bad_reference']);
});

test('6-12: push chạy trong transaction với timeout 30 giây (mặc định 5 giây không đủ cho ~100 bản ghi)', async () => {
  const { db, txOptions } = makeFakeDb();
  await new SyncService(db as any).push('u1', {} as any);
  assert.equal(txOptions[0]!.timeout, 30_000);
});
