import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mobile/core/repositories/category_repository.dart';
import 'package:mobile/models/category_model.dart';
import 'package:mobile/models/enums.dart';
import 'package:mobile/models/transaction_model.dart';

void main() {
  setUpAll(() => Isar.initializeIsarCore(download: true));

  Future<Isar> open() async {
    final dir = await Directory.systemTemp.createTemp('isar_seed_test');
    final isar = await Isar.open([TransactionModelSchema, CategoryModelSchema], directory: dir.path, name: 'seed_test');
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
    return isar;
  }

  test('danh mục hệ thống không bao giờ ở trạng thái chờ push', () async {
    final isar = await open();
    await CategoryRepository(isar).seedDefaultCategories();

    final all = await isar.categoryModels.where().findAll();
    expect(all.length, 12);
    expect(all.every((c) => c.isPredefined && c.isSynced), isTrue);
  });

  test('máy cài bản cũ: danh mục hệ thống đang chờ push được dọn, danh mục của user giữ nguyên', () async {
    final isar = await open();
    final now = DateTime.now();
    CategoryModel mk(String id, {required bool predefined}) => CategoryModel()
      ..syncId = id
      ..name = id
      ..type = TransactionType.expense
      ..isPredefined = predefined
      ..isSynced = false
      ..createdAt = now
      ..updatedAt = now;
    await isar.writeTxn(() => isar.categoryModels.putAll([mk(CategoryRepository.idFood, predefined: true), mk('mine', predefined: false)]));

    await CategoryRepository(isar).seedDefaultCategories();

    expect((await isar.categoryModels.getBySyncId(CategoryRepository.idFood))!.isSynced, isTrue);
    expect((await isar.categoryModels.getBySyncId('mine'))!.isSynced, isFalse);
  });
}
