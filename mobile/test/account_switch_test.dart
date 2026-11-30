import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mobile/core/network/dio_client.dart';
import 'package:mobile/core/repositories/auth_repository.dart';
import 'package:mobile/core/services/avatar_service.dart';
import 'package:mobile/core/services/secure_storage_service.dart';
import 'package:mobile/models/budget_category_model.dart';
import 'package:mobile/models/budget_jar_model.dart';
import 'package:mobile/models/budget_plan_model.dart';
import 'package:mobile/models/category_model.dart';
import 'package:mobile/models/enums.dart';
import 'package:mobile/models/transaction_model.dart';

class _FakeStorage extends SecureStorageService {
  String? userId = 'old';
  @override
  Future<String?> getUserId() async => userId;
  @override
  Future<String?> getEmail() async => 'old@example.com';
  @override
  Future<String?> getAccessToken() async => null;
  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
    required String userId,
    String? email,
    String? name,
  }) async => this.userId = userId;
  @override
  Future<void> clearAll() async => userId = null;
}

class _FakeAvatar implements AvatarService {
  @override
  bool get hasPending => false;
  @override
  Future<void> clear() async {}
  @override
  Future<void> setFromRemote(String? url) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Đăng nhập luôn thành công với tài khoản [userId].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.userId);
  final String userId;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(
        jsonEncode({'accessToken': 'a', 'refreshToken': 'r', 'userId': userId}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() => Isar.initializeIsarCore(download: true));

  Future<(Isar, _FakeStorage, AuthRepository)> setUpRepo(String loginAs, {required bool synced}) async {
    final dir = await Directory.systemTemp.createTemp('isar_account_test');
    final isar = await Isar.open(
      [TransactionModelSchema, CategoryModelSchema, BudgetPlanModelSchema, BudgetJarModelSchema, BudgetCategoryModelSchema],
      directory: dir.path,
      name: 'account_test',
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
    final tx = TransactionModel()
      ..syncId = 'a'
      ..categoryId = 'food'
      ..title = 'a'
      ..amount = 1000
      ..type = TransactionType.expense
      ..paymentMethod = 'CASH'
      ..isSynced = synced
      ..transactionAt = DateTime(2026, 11, 10)
      ..createdAt = DateTime(2026, 11, 10)
      ..updatedAt = DateTime(2026, 11, 10);
    await isar.writeTxn(() => isar.transactionModels.put(tx));
    final storage = _FakeStorage();
    final client = DioClient(storage, adapter: _Adapter(loginAs));
    return (isar, storage, AuthRepository(client, storage, isar, _FakeAvatar()));
  }

  test('tài khoản khác bị chặn khi còn dữ liệu chưa đồng bộ, dữ liệu giữ nguyên', () async {
    final (isar, storage, repo) = await setUpRepo('new', synced: false);

    await expectLater(repo.login('new@example.com', 'x'), throwsA(isA<UnsyncedDataException>()));

    expect(await isar.transactionModels.count(), 1);
    expect(storage.userId, 'old');
  });

  test('đăng nhập lại đúng tài khoản giữ nguyên dữ liệu', () async {
    final (isar, _, repo) = await setUpRepo('old', synced: false);

    await repo.login('old@example.com', 'x');

    expect(await isar.transactionModels.count(), 1);
  });

  test('tài khoản khác được vào khi mọi thứ đã đồng bộ, dữ liệu cũ được dọn', () async {
    final (isar, storage, repo) = await setUpRepo('new', synced: true);

    await repo.login('new@example.com', 'x');

    expect(await isar.transactionModels.count(), 0);
    expect(storage.userId, 'new');
  });
}
