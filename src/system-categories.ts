// Danh mục hệ thống: do server tạo, hiện ở mọi tài khoản. Id phải khớp CategoryRepository (mobile).
// Client không được tạo loại danh mục này qua sync (xem sync.service.ts).
type SystemCategory = { id: string; name: string; icon: string; color: string; type: 'EXPENSE' | 'INCOME'; parentId?: string };

const NEEDS = '6f1c2a10-3b4d-4e5f-8a01-0d1e2f3a4b01';
const WANTS = '6f1c2a10-3b4d-4e5f-8a02-0d1e2f3a4b02';
const SAVINGS = '6f1c2a10-3b4d-4e5f-8a03-0d1e2f3a4b03';
const INCOME = '6f1c2a10-3b4d-4e5f-8a04-0d1e2f3a4b04';

// Cha đứng trước con để insert không vi phạm khóa ngoại parentId.
export const SYSTEM_CATEGORIES: SystemCategory[] = [
  { id: NEEDS, name: 'Thiết yếu', icon: 'home', color: '#FF5722', type: 'EXPENSE' },
  { id: WANTS, name: 'Mong muốn', icon: 'star', color: '#E91E63', type: 'EXPENSE' },
  { id: SAVINGS, name: 'Tiết kiệm/Đầu tư', icon: 'savings', color: '#4CAF50', type: 'EXPENSE' },
  { id: INCOME, name: 'Thu nhập', icon: 'attach_money', color: '#009688', type: 'INCOME' },
  { id: '6f1c2a10-3b4d-4e5f-8b01-0d1e2f3a4c01', name: 'Ăn uống', icon: 'restaurant', color: '#FF9800', type: 'EXPENSE', parentId: NEEDS },
  { id: '6f1c2a10-3b4d-4e5f-8b02-0d1e2f3a4c02', name: 'Di chuyển', icon: 'directions_car', color: '#2196F3', type: 'EXPENSE', parentId: NEEDS },
  { id: '6f1c2a10-3b4d-4e5f-8b03-0d1e2f3a4c03', name: 'Nhà cửa/Hóa đơn', icon: 'receipt', color: '#795548', type: 'EXPENSE', parentId: NEEDS },
  { id: '6f1c2a10-3b4d-4e5f-8b04-0d1e2f3a4c04', name: 'Mua sắm', icon: 'shopping_bag', color: '#9C27B0', type: 'EXPENSE', parentId: WANTS },
  { id: '6f1c2a10-3b4d-4e5f-8b05-0d1e2f3a4c05', name: 'Giải trí', icon: 'movie', color: '#673AB7', type: 'EXPENSE', parentId: WANTS },
  { id: '6f1c2a10-3b4d-4e5f-8b06-0d1e2f3a4c06', name: 'Quỹ dự phòng', icon: 'security', color: '#8BC34A', type: 'EXPENSE', parentId: SAVINGS },
  { id: '6f1c2a10-3b4d-4e5f-8b07-0d1e2f3a4c07', name: 'Đầu tư', icon: 'trending_up', color: '#3F51B5', type: 'EXPENSE', parentId: SAVINGS },
  { id: '6f1c2a10-3b4d-4e5f-8b08-0d1e2f3a4c08', name: 'Lương', icon: 'account_balance_wallet', color: '#009688', type: 'INCOME', parentId: INCOME },
];

/** Tạo các danh mục hệ thống còn thiếu. Chạy lại nhiều lần an toàn; không ghi đè bản đã có (tránh đẩy lại cho client). */
export async function seedSystemCategories(db: {
  category: { createMany(args: { data: object[]; skipDuplicates: boolean }): Promise<unknown> };
}) {
  await db.category.createMany({
    data: SYSTEM_CATEGORIES.map((c) => ({ ...c, userId: null, isPredefined: true })),
    skipDuplicates: true,
  });
}
