import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/reconcile/bank_statement.dart';
import 'package:money_book/core/reconcile/ledger_reconciler.dart';
import 'package:money_book/core/reconcile/merchant_rule.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/core/spreadsheet/csv.dart';
import 'package:money_book/core/spreadsheet/import_parser.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/data/schema.dart';
import 'package:money_book/features/spreadsheet/import_preview_page.dart';
import 'package:money_book/features/spreadsheet/reconcile_report.dart';
import 'package:money_book/services/spreadsheet_service.dart';
import 'package:powersync/powersync.dart';
import 'package:shared_preferences/shared_preferences.dart';

LocalDay d(String iso) => LocalDay.tryParseIso(iso)!;
Decimal n(num v) => Decimal.parse(v.toString());

void main() {
  group('SpreadsheetService', () {
    late Directory dir;
    late PowerSyncDatabase db;
    late LedgerRepository repo;
    late SpreadsheetService service;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mb-sheet');
      db = PowerSyncDatabase(schema: schema, path: '${dir.path}/test.db');
      await db.initialize();
      final household = await LedgerRepository.ensureDefaults(db, baseCurrency: CurrencyCode.krw);
      repo = LedgerRepository(db, household);
      service = SpreadsheetService(repo);
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    const csv = '날짜,구분,금액,통화,계좌,상대 계좌,상대 계좌 입금액,대분류,소분류,내용(가맹점),메모,태그\n'
        '2025-01-05,지출,12000,KRW,현금,,,식비,점심,김밥집,,회사\n'
        '2025-01-06,수입,3000000,KRW,월급통장,,,급여,,1월 급여,,\n'
        '2025-01-07,이체,500000,KRW,월급통장,달러 통장,340,,,환전,,\n'
        'x,지출,1,KRW,현금,,,,,,,\n';

    Future<ImportPreview> preview() async {
      final table = SpreadsheetService.readTable(CSV.encode(CSV.parse(csv)), 'a.csv');
      final context = await service.importContext();
      return ImportParser.preview(table: table, headerRow: ImportParser.detectHeaderRow(table), context: context);
    }

    test('가져오기 → 계좌·분류·거래·업로드 묶음을 만들고, 되돌리면 거래만 지운다', () async {
      final p = await preview();
      expect(p.errorCount, 1);
      expect(p.newAccounts.map((a) => a.name), ['월급통장', '달러 통장']);

      final result = await service.commit(p, includeDuplicates: false, fileName: 'a.csv');
      expect(result.count, 3);

      final accounts = await repo.watchAccounts().first;
      expect(accounts.map((a) => a.name), containsAll(['현금', '월급통장', '달러 통장']));
      final categories = await repo.watchCategories().first;
      final lunch = categories.singleWhere((c) => c.name == '점심');
      final food = categories.singleWhere((c) => c.name == '식비' && c.kind == TransactionKind.expense);
      expect(lunch.parentId, food.id);
      expect(categories.where((c) => c.name == '급여' && c.kind == TransactionKind.income), hasLength(1));

      final txns = await repo.watchAllTransactions().first;
      expect(txns, hasLength(3));
      expect(txns.every((t) => t.importBatchId == result.batchId), isTrue);
      final transfer = txns.singleWhere((t) => t.kind == TransactionKind.transfer);
      expect(transfer.counterAccountId, accounts.singleWhere((a) => a.name == '달러 통장').id);
      expect(txns.singleWhere((t) => t.kind == TransactionKind.expense).tags, ['회사']);

      final batches = await repo.watchImportBatches().first;
      expect(batches.single.rowCount, 3);

      // 같은 파일을 다시 올리면 모두 중복 의심.
      final again = await preview();
      expect(again.duplicateCount, 3);
      expect(again.newAccounts, isEmpty);

      await service.undo(result.batchId);
      expect(await repo.watchAllTransactions().first, isEmpty);
      expect(await repo.watchImportBatches().first, isEmpty);
      expect((await repo.watchAccounts().first).length, 3);
    });

    test('내보낸 CSV는 다시 읽을 수 있다', () async {
      await service.commit(await preview(), includeDuplicates: false, fileName: 'a.csv');
      final bytes = await service.export(ExportFormat.csv);
      final table = SpreadsheetService.readTable(bytes, 'out.csv');
      expect(table.length, 4);
      expect(table[1][0], '2025-01-05');
      final xlsx = await service.export(ExportFormat.xlsx, range: DayRange(d('2025-01-06'), d('2025-01-06')));
      final sheet = SpreadsheetService.readTable(xlsx, 'out.xlsx');
      expect(sheet.length, 2);
    });

    test('읽을 수 없는 파일', () {
      expect(() => SpreadsheetService.readTable([1, 2, 3], 'x.xlsx'), throwsA(SpreadsheetError.unreadableFile));
      expect(() => SpreadsheetService.readTable([], 'x.csv'), throwsA(SpreadsheetError.emptyFile));
    });
  });

  group('SavedMappings', () {
    test('머리글이 같으면 매핑·날짜 순서를 되살린다', () async {
      SharedPreferences.setMockInitialValues({});
      final mapping = ColumnMapping(columns: {ImportField.date: 2, ImportField.amount: 0, ImportField.account: 1});
      await SavedMappings.save(mapping, [' 금액', '계좌 ', '날짜'], dateOrder: AmbiguousDateOrder.monthFirst);
      final loaded = await SavedMappings.load(['금액', '계좌', '날짜']);
      expect(loaded?.mapping, mapping);
      expect(loaded?.dateOrder, AmbiguousDateOrder.monthFirst);
      expect(await SavedMappings.load(['', ' ']), isNull);
    });
  });

  group('ReconcileReport', () {
    BankStatement statement(List<(String, String, num, num, String)> specs, {Decimal? opening, String fileName = 's.xlsx'}) {
      var balance = opening ?? n(1000000);
      final start = balance;
      final rows = <StatementRow>[];
      for (final (i, s) in specs.indexed) {
        balance += n(s.$4) - n(s.$3);
        rows.add(StatementRow(
            id: i, postedDay: d(s.$1), detail: s.$2, reference: s.$5, withdrawal: n(s.$3), deposit: n(s.$4), balance: balance));
      }
      return BankStatement(fileName: fileName, opening: start, rows: rows);
    }

    test('상계 후 가계부와 대조한다', () {
      final s = statement([
        ('2026-11-10', 'GS25 HN', 50000, 0, 'FT1'),
        ('2026-11-11', 'KFC', 80000, 0, 'FT2'),
        ('2026-11-12', 'K MARKET', 30000, 0, 'FT3'),
        ('2026-11-12', 'HOAN TRA K MARKET', 0, 30000, 'FT4'),
      ]);
      final report = ReconcileReport.make(
        statements: [s],
        currency: CurrencyCode.vnd,
        expenses: [LedgerEntry(id: 'a', day: d('2026-11-10'), amount: n(50000), content: '편의점')],
        rules: MerchantRule.defaults,
        knownReferences: {},
      );
      expect(report.isBlocked, isFalse);
      expect(report.offset!.difference, Decimal.zero);
      expect(report.offset!.pairs, hasLength(1));
      expect(report.ledger!.matches, hasLength(1));
      expect(report.ledger!.bankOnly.single.kind, BankOnlyKind.companyExpenseCandidate);
      expect(report.references, {'FT1', 'FT2', 'FT3', 'FT4'});

      final again = ReconcileReport.make(
          statements: [s], currency: CurrencyCode.vnd, expenses: const [], rules: const [], knownReferences: report.references);
      expect(again.warnings.map((w) => w.key), contains('%@: 이미 확인한 거래뿐입니다(새 거래 0건).'));
    });

    test('잔액 체인이 깨지면 멈춘다', () {
      final s = statement([('2026-11-10', 'GS25', 50000, 0, 'FT1')]);
      final broken = BankStatement(fileName: 'b.xlsx', opening: s.opening + n(1), rows: s.rows);
      final report = ReconcileReport.make(
          statements: [broken], currency: CurrencyCode.vnd, expenses: const [], rules: const [], knownReferences: {});
      expect(report.isBlocked, isTrue);
      expect(report.offset, isNull);
      expect(report.warnings.single.isBlocking, isTrue);
    });
  });
}
