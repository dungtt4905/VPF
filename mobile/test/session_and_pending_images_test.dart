import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mobile/core/network/dio_client.dart';
import 'package:mobile/core/repositories/transaction_repository.dart';
import 'package:mobile/core/services/cloud_image_service.dart';
import 'package:mobile/core/services/secure_storage_service.dart';
import 'package:mobile/models/enums.dart';
import 'package:mobile/models/transaction_model.dart';

class _FakeStorage extends SecureStorageService {
  bool cleared = false;
  @override
  Future<String?> getAccessToken() async => cleared ? null : 'access';
  @override
  Future<String?> getRefreshToken() async => cleared ? null : 'refresh';
  @override
  Future<void> clearTokens() async => cleared = true;
}

/// Mọi request trả 401; riêng /auth/refresh trả [refreshStatus].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.refreshStatus);
  final int refreshStatus;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString('{}', options.path.contains('/auth/refresh') ? refreshStatus : 401);

  @override
  void close({bool force = false}) {}
}

class _FakeImages implements CloudImageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  setUpAll(() => Isar.initializeIsarCore(download: true));

  test('server từ chối refresh token -> xóa token và báo hết phiên', () async {
    final storage = _FakeStorage();
    final client = DioClient(storage, adapter: _Adapter(401));

    await expectLater(client.dio.get('/sync/pull'), throwsA(isA<DioException>()));

    expect(storage.cleared, isTrue);
    expect(client.sessionExpired.value, isTrue);
  });

  test('server lỗi lúc refresh -> giữ phiên để thử lại sau', () async {
    final storage = _FakeStorage();
    final client = DioClient(storage, adapter: _Adapter(503));

    await expectLater(client.dio.get('/sync/pull'), throwsA(isA<DioException>()));

    expect(storage.cleared, isFalse);
    expect(client.sessionExpired.value, isFalse);
  });

  test('hasPendingImages vẫn đúng khi bản ghi đã sync nhưng ảnh chưa lên cloud', () async {
    final dir = await Directory.systemTemp.createTemp('isar_pending_test');
    final isar = await Isar.open([TransactionModelSchema], directory: dir.path, name: 'pending_test');
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
    final repo = TransactionRepository(isar, _FakeImages());
    final image = File('${dir.path}/a.jpg')..writeAsBytesSync([1]);
    final tx = TransactionModel()
      ..syncId = 'a'
      ..categoryId = 'food'
      ..title = 'a'
      ..amount = 1000
      ..type = TransactionType.expense
      ..paymentMethod = 'CASH'
      ..isSynced = true
      ..localImagePath = image.path
      ..transactionAt = DateTime(2026, 11, 10)
      ..createdAt = DateTime(2026, 11, 10)
      ..updatedAt = DateTime(2026, 11, 10);
    await isar.writeTxn(() => isar.transactionModels.put(tx));

    expect(await repo.hasPendingImages(), isTrue);

    image.deleteSync();
    expect(await repo.hasPendingImages(), isFalse);
  });
}
