import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;

import '../core/spreadsheet/import_parser.dart';
import '../data/repository.dart';
import '../services/spreadsheet_service.dart';

/// 홈페이지·스토어 스크린샷용 예시 데이터. 디버그 빌드에서 `--dart-define=MB_DEMO_DATA=<기기 안 경로>` 를 줄 때만,
/// 거래가 하나도 없으면 그 파일(CSV·엑셀, 쉼표로 여러 개)을 차례로 가져온다. 출시 빌드에서는 아무것도 하지 않는다.
/// 첫 파일과 같은 이름의 `.accounts.json`([{name, kind, opening, payment, payDay, closeDay}])이 있으면 계좌 종류·시작 잔액도 맞춘다.
/// 예시 파일은 tool/demo_data/make_demo.py 가 만든다.
const _demoData = String.fromEnvironment('MB_DEMO_DATA');

Future<void> seedDemoIfRequested(LedgerRepository repo) async {
  if (kReleaseMode || _demoData.isEmpty) return;
  final files = _demoData.split(',').map((p) => File(p.trim())).where((f) => f.existsSync()).toList();
  if (files.isEmpty) return;
  final count = await repo.db.get('SELECT COUNT(*) AS n FROM transactions WHERE household_id = ?', [repo.householdId]);
  if (count['n'] != 0) return;
  final service = SpreadsheetService(repo);
  for (final file in files) {
    final table = SpreadsheetService.readTable(await file.readAsBytes(), file.path);
    final preview = ImportParser.preview(table: table, context: await service.importContext());
    await service.commit(preview, includeDuplicates: true, fileName: file.uri.pathSegments.last);
    debugPrint('demo: ${file.uri.pathSegments.last} ${preview.importable.length}/${preview.rows.length}건');
  }

  final accountsFile = File(files.first.path.replaceFirst(RegExp(r'\.\w+$'), '.accounts.json'));
  if (!accountsFile.existsSync()) return;
  final accounts = (jsonDecode(await accountsFile.readAsString()) as List).cast<Map<String, dynamic>>();
  await repo.db.writeTransaction((tx) async {
    for (final a in accounts) {
      await tx.execute('UPDATE accounts SET kind = ?, opening_balance = ? WHERE household_id = ? AND name = ?',
          [a['kind'], '${a['opening']}', repo.householdId, a['name']]);
      // 카드: 결제 계좌(이름)·결제일·마감일. 없으면 자산 화면에 "정하세요" 안내가 뜬다.
      if (a['payment'] != null) {
        await tx.execute(
            'UPDATE accounts SET payment_account_id = (SELECT id FROM accounts WHERE household_id = ? AND name = ?), pay_day = ?, close_day = ? '
            'WHERE household_id = ? AND name = ?',
            [repo.householdId, a['payment'], a['payDay'], a['closeDay'], repo.householdId, a['name']]);
      }
    }
  });
}
