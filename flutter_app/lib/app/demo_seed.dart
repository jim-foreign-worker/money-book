import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;

import '../core/spreadsheet/import_parser.dart';
import '../data/repository.dart';
import '../services/spreadsheet_service.dart';

/// 홈페이지·스토어 스크린샷용 예시 데이터. 디버그 빌드에서 `--dart-define=MB_DEMO_CSV=<기기 안 경로>` 를 줄 때만,
/// 거래가 하나도 없으면 그 CSV 를 가져온다. 출시 빌드에서는 아무것도 하지 않는다.
/// 같은 이름의 `.accounts.json`([{name, kind, opening}])이 있으면 계좌 종류·시작 잔액도 맞춘다.
/// 예시 파일은 tool/demo_data/make_demo.py 가 만든다.
const _demoCsv = String.fromEnvironment('MB_DEMO_CSV');

Future<void> seedDemoIfRequested(LedgerRepository repo) async {
  if (kReleaseMode || _demoCsv.isEmpty) return;
  final file = File(_demoCsv);
  if (!file.existsSync()) return;
  final count = await repo.db.get('SELECT COUNT(*) AS n FROM transactions WHERE household_id = ?', [repo.householdId]);
  if (count['n'] != 0) return;
  final service = SpreadsheetService(repo);
  final table = SpreadsheetService.readTable(await file.readAsBytes(), file.path);
  final preview = ImportParser.preview(table: table, context: await service.importContext());
  await service.commit(preview, includeDuplicates: true, fileName: 'demo.csv');

  final accountsFile = File(_demoCsv.replaceFirst(RegExp(r'\.csv$'), '.accounts.json'));
  if (!accountsFile.existsSync()) return;
  final accounts = (jsonDecode(await accountsFile.readAsString()) as List).cast<Map<String, dynamic>>();
  await repo.db.writeTransaction((tx) async {
    for (final a in accounts) {
      await tx.execute('UPDATE accounts SET kind = ?, opening_balance = ? WHERE household_id = ? AND name = ?',
          [a['kind'], '${a['opening']}', repo.householdId, a['name']]);
    }
  });
}
