import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mobile/core/network/dio_client.dart';
import 'package:mobile/core/repositories/budget_plan_repository.dart';
import 'package:mobile/core/repositories/transaction_repository.dart';
import 'package:mobile/core/services/avatar_service.dart';
import 'package:mobile/core/services/secure_storage_service.dart';
import 'package:mobile/core/services/sync_service.dart';
import 'package:mobile/models/budget_category_model.dart';
import 'package:mobile/models/budget_jar_model.dart';
import 'package:mobile/models/budget_plan_model.dart';
import 'package:mobile/models/category_model.dart';
import 'package:mobile/models/enums.dart';
import 'package:mobile/models/transaction_model.dart';

class _Storage extends SecureStorageService {
  @override
  Future<String?> getAccessToken() async => 'token';
  @override
  Future<String?> getLastSyncedAt() async => null;
  @override
  Future<void> saveLastSyncedAt(String value) async {}
}

class _Avatar implements AvatarService {
  @override
  bool get hasPending => false;
  @override
  Future<bool> syncPending() async => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Txns implements TransactionRepository {
  @override
  Future<void> uploadPendingImages() async {}
  @override
  Future<bool> hasPendingImages() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Plans implements BudgetPlanRepository {
  @override
  Future<void> ensureCurrentPlan({DateTime? now}) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Trả [pushBody] cho POST /sync/push, danh sách rỗng cho GET /sync/pull; đếm số lần push.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.pushBody);
  final Map<String, dynamic> pushBody;
  int pushes = 0;
  final List<Map<String, dynamic>> pushBodies = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final isPush = options.path.endsWith('/sync/push');
    if (isPush) {
      pushes++;
      pushBodies.add(options.data as Map<String, dynamic>);
    }
    final body = isPush ? pushBody : {'timestamp': '2026-12-18T00:00:00.000Z'};
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => Isar.initializeIsarCore(download: true));

  CategoryModel cat(String id) => CategoryModel()
    ..syncId = id
    ..name = id
    ..type = TransactionType.expense
    ..isSynced = false
    ..createdAt = DateTime(2026, 12, 1)
    ..updatedAt = DateTime(2026, 12, 1);

  Future<(Isar, SyncService, _Adapter)> setUp(Map<String, dynamic> pushBody, {bool seed = true}) async {
    final dir = await Directory.systemTemp.createTemp('isar_sync_test');
    final isar = await Isar.open(
      [TransactionModelSchema, CategoryModelSchema, BudgetPlanModelSchema, BudgetJarModelSchema, BudgetCategoryModelSchema],
      directory: dir.path,
      name: 'sync_test',
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
    if (seed) await isar.writeTxn(() => isar.categoryModels.putAll([cat('ok'), cat('blocked'), cat('older')]));
    final adapter = _Adapter(pushBody);
    final sync = SyncService(isar, DioClient(_Storage(), adapter: adapter), _Storage(), _Txns(), _Avatar(), _Plans());
    return (isar, sync, adapter);
  }

  test('bản ghi bị server từ chối vì sai chủ sở hữu không bị đánh dấu đã đồng bộ, và không đẩy lại trong phiên', () async {
    final (isar, sync, adapter) = await setUp({
      'success': true,
      'rejected': [
        {'table': 'category', 'id': 'blocked', 'reason': 'not_owner'},
        {'table': 'category', 'id': 'older', 'reason': 'older'},
      ],
    });

    await sync.syncNow();

    Future<bool> synced(String id) async => (await isar.categoryModels.getBySyncId(id))!.isSynced;
    expect(await synced('ok'), isTrue);
    expect(await synced('older'), isTrue); // server đã có bản mới hơn: pull sẽ kéo về
    expect(await synced('blocked'), isFalse);

    await sync.syncNow(); // chỉ còn bản bị chặn -> không gọi push nữa
    expect(adapter.pushes, 1);
  });

  test('push chia lô 100 bản ghi/request và danh mục cha luôn đến server trước con', () async {
    final (isar, sync, adapter) = await setUp({'success': true}, seed: false);
    // 150 danh mục xếp chuỗi: c149 là cha của c148 ... của c0; lưu theo thứ tự con trước cha để buộc phải sắp xếp lại.
    final chain = [for (var i = 0; i < 150; i++) cat('c$i')..parentId = i == 149 ? null : 'c${i + 1}'];
    await isar.writeTxn(() => isar.categoryModels.putAll(chain));
    final tx = TransactionModel()
      ..syncId = 't0'
      ..categoryId = 'c0'
      ..title = 't'
      ..amount = 1
      ..type = TransactionType.expense
      ..paymentMethod = 'CASH'
      ..isSynced = false
      ..transactionAt = DateTime(2026, 12, 1)
      ..createdAt = DateTime(2026, 12, 1)
      ..updatedAt = DateTime(2026, 12, 1);
    await isar.writeTxn(() => isar.transactionModels.put(tx));

    await sync.syncNow();

    expect(adapter.pushes, 2); // 151 bản ghi -> 100 + 51
    final sizes = [
      for (final b in adapter.pushBodies) b.values.fold<int>(0, (n, v) => n + (v as List).length),
    ];
    expect(sizes, [100, 51]);
    final order = [for (final b in adapter.pushBodies) ...(b['categories'] as List).map((c) => c['id'] as String)];
    for (var i = 0; i < 149; i++) {
      expect(order.indexOf('c${i + 1}') < order.indexOf('c$i'), isTrue, reason: 'cha c${i + 1} phải đứng trước con c$i');
    }
    expect(await isar.categoryModels.filter().isSyncedEqualTo(false).count(), 0);
    expect(await isar.transactionModels.filter().isSyncedEqualTo(false).count(), 0);
  });

  test('server cũ không trả rejected: mọi bản ghi được đánh dấu đã đồng bộ như trước', () async {
    final (isar, sync, _) = await setUp({'success': true});

    await sync.syncNow();

    expect(await isar.categoryModels.filter().isSyncedEqualTo(false).count(), 0);
  });

  // Thay đổi dữ liệu local -> tự đồng bộ sau 3 giây. Đăng xuất (stopAutoSync) thì không được chạy nữa.
  Future<int> pushesAfterLocalChange({required bool stop}) async {
    final (isar, sync, adapter) = await setUp({'success': true}, seed: false);
    sync.startAutoSync();
    addTearDown(sync.stopAutoSync); // timer debounce còn treo sẽ chạm Isar đã đóng
    if (stop) await sync.stopAutoSync();
    await isar.writeTxn(() => isar.categoryModels.put(cat('late')));
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    return adapter.pushes;
  }

  test('đối chứng: đang bật auto-sync thì thay đổi local được đẩy lên', () async {
    expect(await pushesAfterLocalChange(stop: false), 1);
  });

  test('14-4: sau stopAutoSync, thay đổi local không còn kích hoạt đồng bộ', () async {
    expect(await pushesAfterLocalChange(stop: true), 0);
  });
}
