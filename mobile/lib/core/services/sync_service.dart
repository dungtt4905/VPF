import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';
import '../../models/budget_plan_model.dart';
import '../../models/budget_jar_model.dart';
import '../../models/budget_category_model.dart';
import '../repositories/budget_plan_repository.dart';
import '../../models/category_model.dart';
import '../../models/transaction_model.dart';
import '../network/dio_client.dart';
import '../repositories/transaction_repository.dart';
import 'avatar_service.dart';
import 'secure_storage_service.dart';

/// Đồng bộ 2 chiều Isar <-> server (offline-first, Last-Write-Wins theo updatedAt).
/// Luồng: upload ảnh chờ -> push bản ghi chưa sync -> pull bản ghi mới từ server.
class SyncService {
  /// Số bản ghi tối đa mỗi request push. ~100 bản ghi ≈ 50-90 KB JSON (dưới giới hạn 1 MB của server) và vừa trong
  /// thời gian tối đa 30 giây của giao dịch phía server (xem sync.service.ts).
  static const _pushBatchSize = 100;

  final Isar _isar;
  final DioClient _api;
  final SecureStorageService _storage;
  final TransactionRepository _transactions;
  final AvatarService _avatar;
  final BudgetPlanRepository _plans;

  bool _syncing = false;
  bool _rerun = false;
  bool _started = false;
  Timer? _debounce;
  Timer? _periodic;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _wasOffline = false;

  /// Bản ghi server từ chối vĩnh viễn (không phải của user / trỏ tới dữ liệu của người khác). Không đẩy lại trong phiên
  /// này để khỏi lặp vô hạn; vẫn `isSynced = false` nên sẽ thử lại khi mở lại app.
  final Set<String> _blocked = {};

  SyncService(this._isar, this._api, this._storage, this._transactions, this._avatar, this._plans);

  /// Tự động đồng bộ (sau 3s) mỗi khi dữ liệu local thay đổi và còn việc chưa đồng bộ.
  void startAutoSync() {
    if (_started) return;
    _started = true;
    void onChange(void _) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 3), () async {
        if (await _hasPendingWork()) await syncNow();
      });
    }

    // Có mạng trở lại (từ trạng thái offline) -> đồng bộ ngay phần dữ liệu đã lưu local.
    _subscriptions.add(Connectivity().onConnectivityChanged.listen((results) {
      final offline = results.isEmpty || results.every((r) => r == ConnectivityResult.none);
      if (!offline && _wasOffline) onChange(null);
      _wasOffline = offline;
    }));

    // Dự phòng: mạng/server/kho ảnh lỗi -> thử lại định kỳ khi còn việc chưa đồng bộ.
    _periodic = Timer.periodic(const Duration(minutes: 2), (_) async {
      if (await _hasPendingWork()) await syncNow();
    });

    _subscriptions.addAll([
      _isar.transactionModels.watchLazy().listen(onChange),
      _isar.categoryModels.watchLazy().listen(onChange),
      _isar.budgetPlanModels.watchLazy().listen(onChange),
      _isar.budgetJarModels.watchLazy().listen(onChange),
      _isar.budgetCategoryModels.watchLazy().listen(onChange),
    ]);
  }

  /// Dừng tự động đồng bộ (khi đăng xuất): hủy timer và mọi listener để không còn chạy ngầm. [startAutoSync] bật lại được.
  Future<void> stopAutoSync() async {
    _started = false;
    _debounce?.cancel();
    _periodic?.cancel();
    _debounce = _periodic = null;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    _blocked.clear(); // phiên mới (có thể là tài khoản khác) bắt đầu lại từ đầu
    _wasOffline = false;
  }

  /// Chạy một vòng đồng bộ. Không ném lỗi: offline/lỗi server sẽ được thử lại ở lần sau.
  Future<void> syncNow() async {
    if (_syncing) {
      _rerun = true; // có thay đổi mới trong lúc đang sync -> chạy thêm một vòng
      return;
    }
    _syncing = true;
    try {
      do {
        _rerun = false;
        if (await _storage.getAccessToken() == null) return;
        await _avatar.syncPending(); // ảnh đại diện đổi lúc offline
        await _transactions.uploadPendingImages(); // để imageUrl có mặt trước khi push
        await _push();
        await _pull();
      } while (_rerun);
    } catch (e) {
      debugPrint('Sync failed: $e');
    } finally {
      _syncing = false;
    }
  }

  /// Bản ghi chưa push, hoặc ảnh chưa upload (bản ghi có thể đã push xong trong khi ảnh upload lỗi).
  Future<bool> _hasPendingWork() async =>
      await _hasUnsynced() || _avatar.hasPending || await _transactions.hasPendingImages();

  Future<bool> _hasUnsynced() async {
    if (_blocked.isEmpty) {
      return await _isar.transactionModels.filter().isSyncedEqualTo(false).count() > 0 ||
          await _isar.categoryModels.filter().isSyncedEqualTo(false).count() > 0 ||
          await _isar.budgetPlanModels.filter().isSyncedEqualTo(false).count() > 0 ||
          await _isar.budgetJarModels.filter().isSyncedEqualTo(false).count() > 0 ||
          await _isar.budgetCategoryModels.filter().isSyncedEqualTo(false).count() > 0;
    }
    final u = await _unsynced();
    return u.cats.isNotEmpty || u.txns.isNotEmpty || u.plans.isNotEmpty || u.jars.isNotEmpty || u.links.isNotEmpty;
  }

  /// Bản ghi chờ đẩy, trừ những bản server đã từ chối trong phiên này.
  Future<({List<CategoryModel> cats, List<TransactionModel> txns, List<BudgetPlanModel> plans, List<BudgetJarModel> jars, List<BudgetCategoryModel> links})>
  _unsynced() async {
    bool ok(String syncId) => !_blocked.contains(syncId);
    return (
      cats: (await _isar.categoryModels.filter().isSyncedEqualTo(false).findAll()).where((e) => ok(e.syncId)).toList(),
      txns: (await _isar.transactionModels.filter().isSyncedEqualTo(false).findAll()).where((e) => ok(e.syncId)).toList(),
      plans: (await _isar.budgetPlanModels.filter().isSyncedEqualTo(false).findAll()).where((e) => ok(e.syncId)).toList(),
      jars: (await _isar.budgetJarModels.filter().isSyncedEqualTo(false).findAll()).where((e) => ok(e.syncId)).toList(),
      links: (await _isar.budgetCategoryModels.filter().isSyncedEqualTo(false).findAll()).where((e) => ok(e.syncId)).toList(),
    );
  }

  /// Chia bản ghi chờ đẩy thành các lô tối đa [_pushBatchSize] bản ghi mỗi request (xem hằng số). Thứ tự bảng giữ nguyên
  /// (danh mục -> giao dịch -> kế hoạch -> hũ -> liên kết) và danh mục cha đứng trước con, vì server từ chối bản ghi
  /// trỏ tới danh mục/kế hoạch/hũ chưa có; một lô lỗi thì các lô trước đó đã được đánh dấu đã đồng bộ.
  Future<void> _push() async {
    final u = await _unsynced();
    final cats = _parentFirst(u.cats);
    var c = 0, t = 0, p = 0, j = 0, l = 0;
    while (c < cats.length || t < u.txns.length || p < u.plans.length || j < u.jars.length || l < u.links.length) {
      var room = _pushBatchSize;
      List<T> take<T>(List<T> all, int from) => all.skip(from).take(room).toList();
      final cs = take(cats, c);
      room -= cs.length;
      final ts = take(u.txns, t);
      room -= ts.length;
      final ps = take(u.plans, p);
      room -= ps.length;
      final js = take(u.jars, j);
      room -= js.length;
      final ls = take(u.links, l);
      c += cs.length;
      t += ts.length;
      p += ps.length;
      j += js.length;
      l += ls.length;
      await _pushChunk(cs, ts, ps, js, ls);
    }
  }

  /// Danh mục cha trước, con sau (hỗ trợ nhiều cấp). Vòng cha-con bất thường thì giữ nguyên phần còn lại, không treo.
  List<CategoryModel> _parentFirst(List<CategoryModel> cats) {
    final ids = {for (final c in cats) c.syncId};
    final sorted = <CategoryModel>[];
    final placed = <String>{};
    var remaining = [...cats];
    while (remaining.isNotEmpty) {
      final next = <CategoryModel>[];
      for (final c in remaining) {
        final parent = c.parentId;
        if (parent == null || !ids.contains(parent) || placed.contains(parent)) {
          sorted.add(c);
          placed.add(c.syncId);
        } else {
          next.add(c);
        }
      }
      if (next.length == remaining.length) {
        sorted.addAll(next);
        break;
      }
      remaining = next;
    }
    return sorted;
  }

  Future<void> _pushChunk(
    List<CategoryModel> cats,
    List<TransactionModel> txns,
    List<BudgetPlanModel> plans,
    List<BudgetJarModel> jars,
    List<BudgetCategoryModel> links,
  ) async {
    final res = await _api.dio.post('/sync/push', data: {
      'categories': cats.map((e) => e.toJson()).toList(),
      'transactions': txns.map((e) => e.toJson()).toList(),
      'budgetPlans': plans.map((e) => e.toJson()).toList(),
      'budgetJars': jars.map((e) => e.toJson()).toList(),
      'budgetCategories': links.map((e) => e.toJson()).toList(),
    });

    // Server cũ không trả `rejected` -> danh sách rỗng, hành vi như trước.
    final blocked = _blockedIds(res.data);
    _blocked.addAll(blocked);
    bool accepted(String syncId) => !blocked.contains(syncId);

    // Chỉ đánh dấu đã sync nếu bản ghi chưa bị sửa tiếp trong lúc push và server không từ chối.
    await _isar.writeTxn(() async {
      for (final c in cats) {
        final cur = await _isar.categoryModels.get(c.id);
        if (cur != null && cur.updatedAt == c.updatedAt && accepted(c.syncId)) {
          cur.isSynced = true;
          await _isar.categoryModels.put(cur);
        }
      }
      for (final t in txns) {
        final cur = await _isar.transactionModels.get(t.id);
        if (cur != null && cur.updatedAt == t.updatedAt && accepted(t.syncId)) {
          cur.isSynced = true;
          await _isar.transactionModels.put(cur);
        }
      }
      for (final p in plans) {
        final cur = await _isar.budgetPlanModels.get(p.id);
        if (cur != null && cur.updatedAt == p.updatedAt && accepted(p.syncId)) {
          cur.isSynced = true;
          await _isar.budgetPlanModels.put(cur);
        }
      }
      for (final j in jars) {
        final cur = await _isar.budgetJarModels.get(j.id);
        if (cur != null && cur.updatedAt == j.updatedAt && accepted(j.syncId)) {
          cur.isSynced = true;
          await _isar.budgetJarModels.put(cur);
        }
      }
      for (final l in links) {
        final cur = await _isar.budgetCategoryModels.get(l.id);
        if (cur != null && cur.updatedAt == l.updatedAt && accepted(l.syncId)) {
          cur.isSynced = true;
          await _isar.budgetCategoryModels.put(cur);
        }
      }
    });
  }

  /// id bản ghi bị server từ chối vì sai chủ sở hữu/khóa ngoại. `older` không tính: bản server mới hơn, pull sẽ kéo về.
  Set<String> _blockedIds(dynamic body) {
    final list = body is Map ? body['rejected'] : null;
    if (list is! List) return {};
    final ids = <String>{};
    for (final r in list) {
      if (r is Map && (r['reason'] == 'not_owner' || r['reason'] == 'bad_reference')) {
        debugPrint('Sync rejected ${r['table']} ${r['id']}: ${r['reason']}');
        ids.add(r['id'] as String);
      }
    }
    return ids;
  }

  Future<void> _pull() async {
    final since = await _storage.getLastSyncedAt();
    final res = await _api.dio.get('/sync/pull', queryParameters: {'lastSyncedAt': ?since});
    final data = res.data as Map<String, dynamic>;

    List<Map<String, dynamic>> rows(String key) => ((data[key] as List?) ?? const []).cast<Map<String, dynamic>>();

    final cats = rows('categories').map(CategoryModel.fromJson).toList();
    final txns = rows('transactions').map(TransactionModel.fromJson).toList();
    final plans = rows('budgetPlans').map(BudgetPlanModel.fromJson).toList();
    final jars = rows('budgetJars').map(BudgetJarModel.fromJson).toList();
    final links = rows('budgetCategories').map(BudgetCategoryModel.fromJson).toList();

    await _isar.writeTxn(() async {
      for (final r in cats) {
        final local = await _isar.categoryModels.getBySyncId(r.syncId);
        if (local != null) {
          // Last-Write-Wins: bản local mới hơn (hoặc bằng) thì giữ, để push lên ở lần sau.
          if (!r.updatedAt.isAfter(local.updatedAt)) continue;
          r.id = local.id;
        }
        await _isar.categoryModels.put(r);
      }
      for (final r in txns) {
        final local = await _isar.transactionModels.getBySyncId(r.syncId);
        if (local != null) {
          if (!r.updatedAt.isAfter(local.updatedAt)) continue;
          r.id = local.id;
          // Giữ ảnh local nếu ảnh cloud không đổi; nếu thiết bị khác đã đổi ảnh thì bỏ ảnh cũ.
          if (local.cloudImageKey == r.cloudImageKey) {
            r.localImagePath = local.localImagePath;
            r.localThumbnailPath = local.localThumbnailPath;
          }
        }
        await _isar.transactionModels.put(r);
      }
      for (final r in plans) {
        final local = await _isar.budgetPlanModels.getBySyncId(r.syncId);
        if (local != null) {
          if (!r.updatedAt.isAfter(local.updatedAt)) continue;
          r.id = local.id;
        }
        await _isar.budgetPlanModels.put(r);
      }
      for (final r in jars) {
        final local = await _isar.budgetJarModels.getBySyncId(r.syncId);
        if (local != null) {
          if (!r.updatedAt.isAfter(local.updatedAt)) continue;
          r.id = local.id;
        }
        await _isar.budgetJarModels.put(r);
      }
      for (final r in links) {
        final local = await _isar.budgetCategoryModels.getBySyncId(r.syncId);
        if (local != null) {
          if (!r.updatedAt.isAfter(local.updatedAt)) continue;
          r.id = local.id;
        }
        await _isar.budgetCategoryModels.put(r);
      }
    });

    // Sang tháng mới trên thiết bị này (hoặc kế hoạch chưa có) -> bảo đảm có kế hoạch tháng hiện tại.
    await _plans.ensureCurrentPlan();

    await _storage.saveLastSyncedAt(data['timestamp'] as String);
  }
}
