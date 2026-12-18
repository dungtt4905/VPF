import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma.service';
import { SyncPushDto } from './dto/sync.dto';

type Row = Record<string, any>;

// Chỉ cho phép các cột có trong schema Prisma (loại bỏ field lạ từ client)
type Model = 'category' | 'transaction' | 'budget' | 'budgetPlan' | 'budgetJar' | 'budgetCategory';

const FIELDS: Record<Model, string[]> = {
  category: ['id', 'userId', 'parentId', 'name', 'icon', 'color', 'type', 'createdAt', 'updatedAt', 'deletedAt'],
  transaction: [
    'id', 'userId', 'categoryId', 'title', 'amount', 'type', 'paymentMethod', 'note',
    'imageUrl', 'imageKey', 'transactionAt', 'createdAt', 'updatedAt', 'deletedAt',
  ],
  budget: [
    'id', 'userId', 'categoryId', 'amount', 'period', 'startDate', 'endDate',
    'alertThreshold', 'rollover', 'createdAt', 'updatedAt', 'deletedAt',
  ],
  budgetPlan: ['id', 'userId', 'periodStart', 'periodEnd', 'expectedIncome', 'createdAt', 'updatedAt', 'deletedAt'],
  budgetJar: [
    'id', 'userId', 'planId', 'jarKey', 'name', 'amount', 'alertThreshold', 'rollover', 'isTotal', 'paidAt',
    'createdAt', 'updatedAt', 'deletedAt',
  ],
  budgetCategory: ['id', 'userId', 'planId', 'jarId', 'categoryId', 'categoryName', 'createdAt', 'updatedAt', 'deletedAt'],
};

// Khóa ngoại mà client điền vào: chỉ chấp nhận khi trỏ tới bản ghi của user (danh mục thì cho thêm danh mục hệ thống)
const REFS: Record<Model, { field: string; model: Model }[]> = {
  category: [{ field: 'parentId', model: 'category' }],
  transaction: [{ field: 'categoryId', model: 'category' }],
  budget: [{ field: 'categoryId', model: 'category' }],
  budgetPlan: [],
  budgetJar: [{ field: 'planId', model: 'budgetPlan' }],
  budgetCategory: [
    { field: 'planId', model: 'budgetPlan' },
    { field: 'jarId', model: 'budgetJar' },
    { field: 'categoryId', model: 'category' },
  ],
};

/** Bản ghi server không ghi: `older` là bản server đã mới hơn hoặc bằng (client không cần đẩy lại). */
export type Rejection = { table: Model; id: string; reason: 'not_owner' | 'bad_reference' | 'older' };

const DATE_FIELDS = [
  'createdAt', 'updatedAt', 'deletedAt', 'transactionAt', 'startDate', 'endDate', 'periodStart', 'periodEnd', 'paidAt',
];

// Mỗi lần push ~100 bản ghi (client chia lô) ≈ 100 lệnh ghi + vài truy vấn kiểm tra ≈ 125 truy vấn. Đã đo ~55 ms/truy vấn
// từ máy dev tới DB cloud -> ~7 giây, vượt mốc mặc định 5 giây của Prisma (lỗi P2028). 30 giây = dư ~4 lần.
const PUSH_TX_TIMEOUT_MS = 30_000;

// Lùi mốc pull để không lỡ bản ghi của một push đang chạy dở (xem pull()).
const PULL_OVERLAP_MS = 30_000;

// Đồng hồ điện thoại có thể lệch nhẹ; quá mức này thì coi là sai và kẹp về giờ server (xem clampUpdatedAt).
const MAX_CLOCK_SKEW_MS = 5 * 60_000;

/**
 * Last-Write-Wins dựa trên updatedAt do client gửi, nên phải chặn giá trị ở tương lai: nếu không, một bản ghi
 * mang năm 2099 sẽ thắng mọi lần sửa hợp lệ về sau. Kẹp (không từ chối) để bản ghi vẫn lên server, không làm kẹt cả lô.
 */
export function clampUpdatedAt(value: unknown, now = Date.now()): Date {
  const t = new Date(value as string).getTime();
  return Number.isNaN(t) || t > now + MAX_CLOCK_SKEW_MS ? new Date(now) : new Date(t);
}

@Injectable()
export class SyncService {
  constructor(private prisma: PrismaService) {}

  async push(userId: string, data: SyncPushDto) {
    // Toàn bộ push nằm trong một transaction: thứ tự category -> transaction -> budget -> plan -> jar -> liên kết
    const rejected = await this.prisma.$transaction(
      async (tx) => {
        const db = tx as any;
        return [
          ...(await this.processTable(db, 'category', userId, this.sortCategoriesParentFirst(data.categories))),
          ...(await this.processTable(db, 'transaction', userId, data.transactions)),
          ...(await this.processTable(db, 'budget', userId, data.budgets)),
          ...(await this.processTable(db, 'budgetPlan', userId, data.budgetPlans)),
          ...(await this.processTable(db, 'budgetJar', userId, data.budgetJars)),
          ...(await this.processTable(db, 'budgetCategory', userId, data.budgetCategories)),
        ];
      },
      { timeout: PUSH_TX_TIMEOUT_MS, maxWait: 10_000 },
    );

    // `rejected` là trường thêm vào: app cũ bỏ qua nó, vẫn đọc `success` như trước
    return { success: true, timestamp: new Date().toISOString(), rejected };
  }

  async pull(userId: string, since: Date) {
    const db = this.prisma as any;
    // Chốt mốc thời gian trước khi query để không bỏ sót bản ghi cập nhật giữa chừng.
    // Mốc lùi lại PULL_OVERLAP_MS: một lần push đang chạy dở (syncedAt đã gán nhưng chưa commit) lúc pull sẽ chưa
    // thấy bản ghi đó; lùi mốc để lần pull sau kéo lại. Kéo trùng vô hại vì client chỉ ghi đè khi bản ghi mới hơn.
    const timestamp = new Date(Date.now() - PULL_OVERLAP_MS).toISOString();

    // Danh mục của chính user + danh mục hệ thống (không thuộc user nào)
    const categories = await db.category.findMany({
      where: {
        OR: [{ userId }, { isPredefined: true, userId: null }],
        syncedAt: { gt: since },
      },
    });

    const transactions = await db.transaction.findMany({
      where: { userId, syncedAt: { gt: since } },
    });

    const budgets = await db.budget.findMany({
      where: { userId, syncedAt: { gt: since } },
    });

    const budgetPlans = await db.budgetPlan.findMany({
      where: { userId, syncedAt: { gt: since } },
    });
    const budgetJars = await db.budgetJar.findMany({
      where: { userId, syncedAt: { gt: since } },
    });
    const budgetCategories = await db.budgetCategory.findMany({
      where: { userId, syncedAt: { gt: since } },
    });

    // Prisma Decimal serialize thành chuỗi JSON; ép về number để Flutter (`as num`) parse được
    const toNumber = (rows: Row[]) => rows.map((r) => ({ ...r, amount: Number(r.amount) }));
    const planToNumber = (rows: Row[]) => rows.map((r) => ({ ...r, expectedIncome: Number(r.expectedIncome) }));

    return {
      categories,
      transactions: toNumber(transactions),
      budgets: toNumber(budgets),
      budgetPlans: planToNumber(budgetPlans),
      budgetJars: toNumber(budgetJars),
      budgetCategories,
      timestamp,
    };
  }

  /** Sắp xếp để danh mục cha luôn đứng trước con (hỗ trợ nhiều cấp trong cùng batch). */
  private sortCategoriesParentFirst(categories?: Row[]): Row[] | undefined {
    if (!categories || categories.length === 0) return categories;

    const ids = new Set(categories.map((c) => c.id));
    const sorted: Row[] = [];
    const placed = new Set<string>();
    let remaining = [...categories];

    while (remaining.length > 0) {
      const next: Row[] = [];
      for (const c of remaining) {
        // Đặt được nếu là gốc, cha nằm ngoài batch (đã có trong DB), hoặc cha đã được đặt
        if (!c.parentId || !ids.has(c.parentId) || placed.has(c.parentId)) {
          sorted.push(c);
          placed.add(c.id);
        } else {
          next.push(c);
        }
      }
      if (next.length === remaining.length) {
        sorted.push(...next); // vòng lặp cha-con bất thường: không để treo
        break;
      }
      remaining = next;
    }
    return sorted;
  }

  private async processTable(
    db: any,
    modelName: Model,
    userId: string,
    incomingData?: Row[],
  ): Promise<Rejection[]> {
    const rejected: Rejection[] = [];
    if (!incomingData || incomingData.length === 0) return rejected;

    const ids = incomingData.map((item) => item.id);
    const existingRecords: Row[] = await db[modelName].findMany({ where: { id: { in: ids } } });
    const existingMap = new Map<string, Row>(existingRecords.map((item) => [item.id, item]));
    const validRefs = await this.loadValidRefs(db, modelName, userId, incomingData);
    const accepted = new Set<string>(); // id đã ghi trong lô này (danh mục con có thể trỏ tới cha cùng lô)

    // Tuần tự (không Promise.all) để giữ thứ tự cha -> con trong transaction
    for (const item of incomingData) {
      const existItem = existingMap.get(item.id);
      const reject = (reason: Rejection['reason']) => void rejected.push({ table: modelName, id: item.id, reason });

      // Khóa ngoại phải trỏ tới bản ghi của chính user (hoặc danh mục hệ thống), không phải của người khác
      const badRef = REFS[modelName].some((ref) => {
        const target = item[ref.field];
        return target != null && !validRefs[ref.field]!.has(target) && !(ref.model === modelName && accepted.has(target));
      });
      if (badRef) {
        reject('bad_reference');
        continue;
      }

      const payload: Row = {};
      for (const key of FIELDS[modelName]) {
        if (item[key] !== undefined) payload[key] = item[key];
      }

      // Mọi bản ghi sync thuộc user đang đăng nhập. Danh mục hệ thống (userId null) chỉ do server seed,
      // không nhận cờ isPredefined từ client (xem system-categories.ts).
      payload.userId = userId;

      for (const key of DATE_FIELDS) {
        if (payload[key]) payload[key] = new Date(payload[key]);
      }

      payload.updatedAt = clampUpdatedAt(item.updatedAt);

      // Mốc do máy chủ gán (không tin giờ thiết bị): pull lọc theo cột này nên bản ghi sửa ngoại tuyến rồi push muộn
      // vẫn được các thiết bị khác kéo về
      payload.syncedAt = new Date();

      // Last-Write-Wins
      if (!existItem) {
        await db[modelName].create({ data: payload });
        accepted.add(item.id);
      } else {
        // Không cho ghi đè bản ghi của user khác (hoặc danh mục hệ thống)
        if (existItem.userId !== userId) {
          reject('not_owner');
          continue;
        }
        if (payload.updatedAt > new Date(existItem.updatedAt)) {
          const { id: _id, ...data } = payload;
          await db[modelName].update({ where: { id: item.id }, data });
        } else {
          reject('older');
        }
        accepted.add(item.id);
      }
    }
    return rejected;
  }

  /** Với mỗi khóa ngoại của bảng, trả về tập id (trong lô này) mà user được phép trỏ tới. */
  private async loadValidRefs(db: any, modelName: Model, userId: string, rows: Row[]) {
    const result: Record<string, Set<string>> = {};
    for (const ref of REFS[modelName]) {
      const wanted = [...new Set(rows.map((r) => r[ref.field]).filter((v) => v != null))];
      const owner = ref.model === 'category' ? { OR: [{ userId }, { userId: null }] } : { userId };
      const found: Row[] = wanted.length ? await db[ref.model].findMany({ where: { id: { in: wanted }, ...owner } }) : [];
      result[ref.field] = new Set(found.map((r) => r.id));
    }
    return result;
  }
}
