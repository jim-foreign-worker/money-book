// 기기 DB 의 변경을 서버(Supabase) 행으로 바꿔 올린다. PowerSync 연결(cloud.dart)이 쓴다.

import 'dart:convert';

import 'package:powersync/powersync.dart';

/// 기기 DB 는 참/거짓을 0/1 로 저장한다. 서버에서는 boolean.
const _boolColumns = {'is_hidden', 'is_active', 'is_receipt'};

/// 로그인 전에 만든 행의 주인·작성자('local')는 올릴 때 로그인한 사용자로 바꾼다.
const _userColumns = {'owner_id', 'created_by'};

/// 서버에 올리지 않는 표: 서버가 관리하고 기기는 받기만 한다.
const downloadOnlyTables = {'household_members'};

Map<String, Object?> serverRow(Map<String, Object?> data, {required String userId, required String localUserId}) => {
      for (final MapEntry(:key, :value) in data.entries)
        key: switch (key) {
          _ when _boolColumns.contains(key) && value is num => value != 0,
          _ when _userColumns.contains(key) && value == localUserId => userId,
          _ => value,
        },
    };

/// 서버가 거부한 변경(권한·제약 위반)인가. 다시 보내도 같으므로 버린다. 서버 값이 다시 내려와 기기 값이 되돌아간다.
/// 22xxx 잘못된 값, 23xxx 제약 위반, 42501 권한(RLS), P0001 트리거가 막음.
bool isRejectedByServer(String? code) =>
    code != null && (code.startsWith('22') || code.startsWith('23') || code == '42501' || code == 'P0001');

/// 서버 쪽 쓰기. 연결(cloud.dart)은 Supabase 로 하고, 테스트는 가짜로 바꾼다.
/// 서버가 거부하면(권한·제약) [UploadRejected] 를 던지고, 네트워크 등 다시 해 볼 오류는 그대로 던진다.
abstract class UploadTarget {
  /// 행이 있으면 고치고 true. 없거나 보이지 않으면 false.
  Future<bool> update(String table, String id, Map<String, Object?> data);
  Future<void> insert(String table, Map<String, Object?> row);
  Future<void> delete(String table, String id);
}

class UploadRejected implements Exception {
  const UploadRejected(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'UploadRejected($code)';
}

/// 변경 묶음 하나를 올린다. 올린 뒤 묶음을 끝낸다.
///
/// - 새 행(PUT)은 먼저 고쳐 보고, 없으면 넣는다. upsert(INSERT … ON CONFLICT)는 쓰지 않는다:
///   Postgres 는 그때 새 행에 읽기 정책도 검사하는데, 가계부·계좌의 읽기 정책은 행이 들어간 뒤에야 참이 되므로
///   새 행이 모두 권한 오류(42501)로 거부된다.
/// - 서버가 거부한 행은 버리지 않고 이 기기의 rejected_uploads 에 남기고 다음 행을 계속 올린다.
///   묶음째 버리면 그 안의 다른 행까지 서버에 없게 되고, 다음 동기화 때 기기에서도 지워진다.
/// - 네트워크 등 다른 오류는 그대로 던진다(묶음을 끝내지 않아 PowerSync 가 다시 시도한다. 같은 행을 다시 보내도 결과가 같다).
///
/// 서버가 거부한 행 수를 돌려준다.
Future<int> uploadCrudTransaction(PowerSyncDatabase db, CrudTransaction tx, UploadTarget target,
    {required String userId, required String localUserId}) async {
  var rejected = 0;
  for (final op in tx.crud) {
    if (downloadOnlyTables.contains(op.table)) continue;
    final data = serverRow(op.opData ?? const {}, userId: userId, localUserId: localUserId);
    try {
      switch (op.op) {
        case UpdateType.put:
          if (!await target.update(op.table, op.id, data)) await target.insert(op.table, {...data, 'id': op.id});
        case UpdateType.patch:
          if (data.isNotEmpty) await target.update(op.table, op.id, data);
        case UpdateType.delete:
          await target.delete(op.table, op.id);
      }
    } on UploadRejected catch (e) {
      rejected++;
      await db.execute(
        'INSERT INTO rejected_uploads (id, table_name, row_id, op, data, code, message, created_at) VALUES (uuid(), ?, ?, ?, ?, ?, ?, ?)',
        [op.table, op.id, op.op.name, jsonEncode(op.opData), e.code, e.message, DateTime.now().toUtc().toIso8601String()],
      );
    }
  }
  await tx.complete();
  return rejected;
}
