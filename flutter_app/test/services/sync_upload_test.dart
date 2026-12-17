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

  @override
  Future<Set<String>> existingIds(String table, List<String> ids) async {
    calls.add('existing $table ${ids.length}');
    if (offline) throw const SocketException('offline');
    return {for (final id in ids) if (rows[table]?.containsKey(id) ?? false) id};
  }

  @override
  Future<void> insertAll(String table, List<Map<String, Object?>> list) async {
    calls.add('insertAll $table ${list.length}');
    for (final row in list) {
      _check(row['id'] as String); // 하나라도 거부되면 하나도 넣지 않는다
    }
    for (final row in list) {
      (rows[table] ??= {})[row['id'] as String] = {...row};
    }
  }

  @override
  Future<void> deleteAll(String table, List<String> ids) async {
    calls.add('deleteAll $table ${ids.length}');
    ids.forEach(_check);
    for (final id in ids) {
      rows[table]?.remove(id);
    }
  }
}

void main() {
  test('올릴 때 0/1 은 참/거짓, 로그인 전 주인은 로그인한 사용자로', () {
    final row = serverRow({'is_hidden': 1, 'is_active': 0, 'owner_id': 'local', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1},
        userId: 'u1', localUserId: 'local');
    expect(row, {'is_hidden': true, 'is_active': false, 'owner_id': 'u1', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1});
    expect(serverRow({'refund_pending': 1}, userId: 'u1', localUserId: 'local'), {'refund_pending': true});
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

    Future<int> uploadNext() async {
      final batch = (await db.getCrudBatch(limit: 500))!;
      return uploadChanges(db, batch.crud, batch.complete, server, userId: 'u1', localUserId: 'local');
    }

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
      expect(await db.getCrudBatch(), isNull);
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
      expect(await db.getCrudBatch(), isNull, reason: '묶음은 끝났다');
    });

    test('네트워크 오류면 묶음을 끝내지 않아 다시 시도한다', () async {
      await addCategory('건강');
      server.offline = true;
      await expectLater(uploadNext(), throwsA(isA<SocketException>()));
      expect(await db.getCrudBatch(), isNotNull);
      expect(await db.getAll('SELECT * FROM rejected_uploads'), isEmpty);

      server.offline = false;
      await uploadNext();
      expect(server.rows['categories'], hasLength(1));
    });

    test('이어진 새 행은 있는지 한 번 묻고 한 번에 넣는다', () async {
      final ids = <String>[];
      await db.writeTransaction((tx) async {
        for (var i = 0; i < 250; i++) {
          final id = newId();
          ids.add(id);
          await tx.execute("INSERT INTO categories (id, household_id, kind, name) VALUES (?, 'h', 'expense', ?)", [id, 'c$i']);
        }
      });
      expect(await uploadNext(), 0);
      // 행마다 고쳐 보고 넣으면 500번이다.
      expect(server.calls, ['existing categories 100', 'insertAll categories 100', 'existing categories 100', 'insertAll categories 100', 'existing categories 50', 'insertAll categories 50']);
      expect(server.rows['categories'], hasLength(250));
      expect(await db.getCrudBatch(), isNull);
    });

    test('여러 번 나눠 쓴 변경도 함께 묶고, 서버에 이미 있는 행만 하나씩 고친다', () async {
      final a = await addCategory('식비');
      final b = await addCategory('교통');
      server.rows['categories'] = {a: {'id': a, 'name': '옛 이름'}};
      await uploadNext();
      expect(server.calls, ['existing categories 2', 'insert categories', 'update categories']);
      expect(server.rows['categories']![a]!['name'], '식비');
      expect(server.rows['categories']![b]!['name'], '교통', reason: '하나 남은 새 행은 따로 넣는다');
    });

    test('묶음이 거부되면 한 행씩 다시 보내 거부된 행만 남긴다', () async {
      final ids = [for (final n in ['가', '나', '다', '라']) await addCategory(n)];
      server.reject.add(ids[2]);
      expect(await uploadNext(), 1);
      expect(server.rows['categories']!.keys.toSet(), {ids[0], ids[1], ids[3]});
      expect((await db.get('SELECT row_id FROM rejected_uploads'))['row_id'], ids[2]);
    });

    test('묶음 안의 다른 새 행을 가리키는 행에서는 묶음을 끊는다', () async {
      final a = await addCategory('부모');
      final b = newId();
      await db.execute("INSERT INTO categories (id, household_id, kind, name, parent_id) VALUES (?, 'h', 'expense', '자식', ?)", [b, a]);
      await addCategory('다음');
      await uploadNext();
      // a 만 먼저 올라가고, b 부터 새 묶음.
      expect(server.calls.first, 'update categories');
      expect(server.calls.skip(2).first, 'existing categories 2');
      expect(server.rows['categories'], hasLength(3));
    });

    test('이어진 삭제는 한 번에 지운다', () async {
      final ids = [for (final n in ['가', '나', '다']) await addCategory(n)];
      await uploadNext();
      server.calls.clear();
      await db.execute('DELETE FROM categories');
      await uploadNext();
      expect(server.calls, ['deleteAll categories 3']);
      expect(server.rows['categories'], isEmpty);
      expect(ids, hasLength(3));
    });
  });
}
