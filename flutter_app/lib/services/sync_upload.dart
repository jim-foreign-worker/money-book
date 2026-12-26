// 기기 DB 의 변경을 서버(Supabase) 행으로 바꿔 올린다. PowerSync 연결(cloud.dart)이 쓴다.

import 'dart:convert';

import 'package:powersync/powersync.dart';

/// 기기 DB 는 참/거짓을 0/1 로 저장한다. 서버에서는 boolean.
const _boolColumns = {'is_hidden', 'is_active', 'is_receipt', 'refund_pending', 'billing_pending'};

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
  /// 지운다. 지울 권한이 없어 행이 남으면 [UploadRejected].
  Future<void> delete(String table, String id);

  /// [ids] 가운데 서버에 있고 이 사용자에게 보이는 것.
  Future<Set<String>> existingIds(String table, List<String> ids);

  /// 여러 행을 한 번에 넣는다. 하나라도 거부되면 하나도 들어가지 않는다(한 문장).
  Future<void> insertAll(String table, List<Map<String, Object?>> rows);

  /// 여러 행을 한 번에 지운다. 하나라도 거부되면(지울 권한이 없어 남은 행 포함) [UploadRejected] 를 던진다.
  Future<void> deleteAll(String table, List<String> ids);
}

class UploadRejected implements Exception {
  const UploadRejected(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'UploadRejected($code)';
}

/// 한 번에 묶어 보내는 행 수. 있는지 묻는 요청이 id 를 주소에 담으므로 너무 크게 하지 않는다.
const uploadChunk = 100;

/// 변경 목록을 올리고, 다 올리면 [complete] 로 끝낸다. 서버가 거부한 행 수를 돌려준다.
///
/// - 같은 표에 이어진 새 행(PUT)은 묶는다: 서버에 이미 있는 id 를 한 번에 묻고, 없는 행은 한 번에 넣고, 있는 행만 하나씩 고친다.
///   행마다 "고쳐 보고 없으면 넣기"를 하면 새 행 하나에 왕복이 두 번이라 엑셀 가져오기 같은 큰 묶음이 몇 분씩 걸렸다.
///   묶음 안의 다른 새 행을 가리키는 행(수수료 → 이체 등)에서는 묶음을 끊는다. 같은 문장 안의 행은 서버 검사에서 안 보일 수 있다.
/// - 같은 표에 이어진 삭제도 한 번에 지운다.
/// - 묶음이 거부되면(한 행이라도) 그 묶음만 한 행씩 다시 보내, 거부된 행만 골라낸다.
/// - 새 행(PUT)은 upsert(INSERT … ON CONFLICT)로 넣지 않는다:
///   Postgres 는 그때 새 행에 읽기 정책도 검사하는데, 가계부·계좌의 읽기 정책은 행이 들어간 뒤에야 참이 되므로
///   새 행이 모두 권한 오류(42501)로 거부된다.
/// - 서버가 거부한 행은 버리지 않고 이 기기의 rejected_uploads 에 남기고 다음 행을 계속 올린다.
///   묶음째 버리면 그 안의 다른 행까지 서버에 없게 되고, 다음 동기화 때 기기에서도 지워진다.
/// - 네트워크 등 다른 오류는 그대로 던진다(끝내지 않아 PowerSync 가 다시 시도한다. 같은 행을 다시 보내도 결과가 같다).
Future<int> uploadChanges(PowerSyncDatabase db, List<CrudEntry> ops, Future<void> Function() complete, UploadTarget target,
    {required String userId, required String localUserId}) async {
  var rejected = 0;
  Map<String, Object?> rowOf(CrudEntry op) => serverRow(op.opData ?? const {}, userId: userId, localUserId: localUserId);

  Future<void> keep(CrudEntry op, UploadRejected e) async {
    rejected++;
    await db.execute(
      'INSERT INTO rejected_uploads (id, table_name, row_id, op, data, code, message, created_at) VALUES (uuid(), ?, ?, ?, ?, ?, ?, ?)',
      [op.table, op.id, op.op.name, jsonEncode(op.opData), e.code, e.message, DateTime.now().toUtc().toIso8601String()],
    );
  }

  Future<void> one(CrudEntry op) async {
    final data = rowOf(op);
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
      await keep(op, e);
    }
  }

  Future<void> puts(List<CrudEntry> run) async {
    final table = run.first.table;
    final Set<String> existing;
    try {
      existing = await target.existingIds(table, [for (final op in run) op.id]);
    } on UploadRejected {
      for (final op in run) {
        await one(op);
      }
      return;
    }
    final fresh = [for (final op in run) if (!existing.contains(op.id)) op];
    if (fresh.length == 1) {
      final op = fresh.single; // 서버에 없다는 것을 방금 물었으니 바로 넣는다
      try {
        await target.insert(table, {...rowOf(op), 'id': op.id});
      } on UploadRejected catch (e) {
        await keep(op, e);
      }
    } else if (fresh.isNotEmpty) {
      try {
        await target.insertAll(table, [for (final op in fresh) {...rowOf(op), 'id': op.id}]);
      } on UploadRejected {
        for (final op in fresh) {
          await one(op);
        }
      }
    }
    for (final op in run) {
      if (existing.contains(op.id)) await one(op);
    }
  }

  Future<void> deletes(List<CrudEntry> run) async {
    try {
      await target.deleteAll(run.first.table, [for (final op in run) op.id]);
    } on UploadRejected {
      for (final op in run) {
        await one(op);
      }
    }
  }

  final todo = [for (final op in ops) if (!downloadOnlyTables.contains(op.table)) op];
  var i = 0;
  while (i < todo.length) {
    final first = todo[i];
    final run = [first];
    if (first.op != UpdateType.patch) {
      final ids = {first.id};
      for (var j = i + 1; j < todo.length && run.length < uploadChunk; j++) {
        final op = todo[j];
        if (op.op != first.op || op.table != first.table || ids.contains(op.id)) break;
        if (op.op == UpdateType.put && (op.opData?.values.any(ids.contains) ?? false)) break;
        run.add(op);
        ids.add(op.id);
      }
    }
    i += run.length;
    if (run.length == 1) {
      await one(first);
    } else if (first.op == UpdateType.put) {
      await puts(run);
    } else {
      await deletes(run);
    }
  }
  await complete();
  return rejected;
}
