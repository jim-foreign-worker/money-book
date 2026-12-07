import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/data/repository.dart' show newId;
import 'package:money_book/data/schema.dart';
import 'package:money_book/services/sync_upload.dart';
import 'package:powersync/powersync.dart';

/// 서버 대신 행을 들고 있는 가짜. [reject] 에 든 id 는 서버가 거부, [offline] 이면 네트워크 오류.
class FakeTarget implements UploadTarget {
  final rows = <String, Map<String, Map<String, Object?>>>{};
  final calls = <String>[];
  final reject = <String>{};
  bool offline = false;

  void _check(String id) {
    if (offline) throw const SocketException('offline');
    if (reject.contains(id)) throw const UploadRejected('42501', 'new row violates row-level security policy');
  }

  @override
  Future<bool> update(String table, String id, Map<String, Object?> data) async {
    calls.add('update $table');
    _check(id);
    final row = rows[table]?[id];
    if (row == null) return false;
    row.addAll(data);
    return true;
  }

  @override
  Future<void> insert(String table, Map<String, Object?> row) async {
    calls.add('insert $table');
    _check(row['id'] as String);
    (rows[table] ??= {})[row['id'] as String] = {...row};
  }

  @override
  Future<void> delete(String table, String id) async {
    calls.add('delete $table');
    _check(id);
    rows[table]?.remove(id);
  }
}

void main() {
  test('올릴 때 0/1 은 참/거짓, 로그인 전 주인은 로그인한 사용자로', () {
    final row = serverRow({'is_hidden': 1, 'is_active': 0, 'owner_id': 'local', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1},
        userId: 'u1', localUserId: 'local');
    expect(row, {'is_hidden': true, 'is_active': false, 'owner_id': 'u1', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1});
  });

  test('권한·제약 위반은 버리고, 네트워크 등은 다시 시도', () {
    for (final code in ['42501', '23505', '22P02', 'P0001']) {
      expect(isRejectedByServer(code), isTrue, reason: code);
    }
    for (final code in [null, 'PGRST301', '08006', '57014']) {
      expect(isRejectedByServer(code), isFalse, reason: '$code');
    }
    expect(downloadOnlyTables, contains('household_members'));
  });

  group('묶음 올리기', () {
    late Directory dir;
    late PowerSyncDatabase db;
    late FakeTarget server;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mbupload');
      db = PowerSyncDatabase(schema: schema, path: '${dir.path}/t.db');
      await db.initialize();
      server = FakeTarget();
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<String> addCategory(String name) async {
      final id = newId();
      await db.execute("INSERT INTO categories (id, household_id, kind, name) VALUES (?, 'h', 'expense', ?)", [id, name]);
      return id;
    }

    Future<int> uploadNext() async => uploadCrudTransaction(db, (await db.getNextCrudTransaction())!, server, userId: 'u1', localUserId: 'local');

    test('새 행은 넣고(upsert 아님), 있는 행은 고친다', () async {
      final a = await addCategory('식비');
      expect(await uploadNext(), 0);
      expect(server.calls, ['update categories', 'insert categories']);
      expect(server.rows['categories']![a]!['name'], '식비');

      server.calls.clear();
      await db.execute("UPDATE categories SET name = '외식' WHERE id = ?", [a]);
      await uploadNext();
      expect(server.calls, ['update categories']);
      expect(server.rows['categories']![a]!['name'], '외식');
      expect(await db.getNextCrudTransaction(), isNull);
    });

    test('거부된 행만 따로 보관하고 같은 묶음의 다른 행은 올린다', () async {
      late String bad, good;
      await db.writeTransaction((tx) async {
        for (final (name, isBad) in [('교통', true), ('간식', false)]) {
          final id = newId();
          await tx.execute("INSERT INTO categories (id, household_id, kind, name) VALUES (?, 'h', 'expense', ?)", [id, name]);
          isBad ? bad = id : good = id;
        }
      });
      server.reject.add(bad);
      expect(await uploadNext(), 1);
      expect(server.rows['categories']!.keys, [good]);
      final kept = await db.get('SELECT * FROM rejected_uploads');
      expect(kept['row_id'], bad);
      expect(kept['table_name'], 'categories');
      expect(kept['op'], 'put');
      expect(kept['code'], '42501');
      expect(kept['data'], contains('교통'));
      expect(await db.getNextCrudTransaction(), isNull, reason: '묶음은 끝났다');
    });

    test('네트워크 오류면 묶음을 끝내지 않아 다시 시도한다', () async {
      await addCategory('건강');
      server.offline = true;
      await expectLater(uploadNext(), throwsA(isA<SocketException>()));
      expect(await db.getNextCrudTransaction(), isNotNull);
      expect(await db.getAll('SELECT * FROM rejected_uploads'), isEmpty);

      server.offline = false;
      await uploadNext();
      expect(server.rows['categories'], hasLength(1));
    });
  });
}
