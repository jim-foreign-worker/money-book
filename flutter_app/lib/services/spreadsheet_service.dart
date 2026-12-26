import 'dart:io' show File, Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/currency_code.dart';
import '../core/local_day.dart';
import '../core/records.dart';
import '../core/spreadsheet/csv.dart';
import '../core/spreadsheet/export_builder.dart';
import '../core/spreadsheet/import_parser.dart';
import '../core/spreadsheet/xlsx.dart';
import '../data/ledger_snapshot.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'analytics.dart';

/// 파일을 읽지 못했을 때. [messageKey] 는 tr() 키(한국어 원문).
enum SpreadsheetError implements Exception {
  unreadableFile,
  emptyFile;

  String get messageKey => switch (this) {
        SpreadsheetError.unreadableFile => '파일을 읽을 수 없습니다. .xlsx 또는 .csv 파일인지 확인해 주세요.',
        SpreadsheetError.emptyFile => '파일에 내용이 없습니다.',
      };

  @override
  String toString() => messageKey;
}

enum ExportFormat {
  xlsx,
  csv;

  String get extension => name;

  String get mimeType => switch (this) {
        ExportFormat.xlsx => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ExportFormat.csv => 'text/csv',
      };
}

/// 미리보기로 넘길 업로드 한 건.
class PendingImport {
  PendingImport({required this.fileName, required this.table, required this.context});

  final String fileName;
  final List<List<String>> table;
  final ImportContext context;
}

/// 저장 결과.
class ImportCommitResult {
  const ImportCommitResult({required this.batchId, required this.count});

  final String batchId;
  final int count;
}

/// 엑셀 업로드(F23)·다운로드(F14)를 저장소와 잇는다. Swift `SpreadsheetService` 이식.
class SpreadsheetService {
  SpreadsheetService(this.repo);

  final LedgerRepository repo;

  // ───────── 파일 → 표 ─────────

  /// 파일 내용을 표로 만든다. 확장자가 xlsx 면 첫 시트, 아니면 CSV(UTF-8·UTF-16·CP949).
  static List<List<String>> readTable(List<int> bytes, String fileName) {
    List<List<String>> table;
    if (p.extension(fileName).toLowerCase() == '.xlsx') {
      final List<ReadSheet> sheets;
      try {
        sheets = XLSXReader.read(bytes);
      } on XLSXError {
        throw SpreadsheetError.unreadableFile;
      }
      if (sheets.isEmpty) throw SpreadsheetError.emptyFile;
      table = sheets.first.rows;
    } else {
      final text = CSV.decode(bytes);
      if (text == null) throw SpreadsheetError.unreadableFile;
      table = CSV.parse(text);
    }
    if (table.isEmpty) throw SpreadsheetError.emptyFile;
    return table;
  }

  // ───────── 업로드 ─────────

  Future<LedgerSnapshot> _snapshot() async => LedgerSnapshot(
        household: await repo.watchHousehold().first,
        accounts: await repo.watchAccounts().first,
        categories: await repo.watchCategories().first,
        rates: await repo.watchRates().first,
      );

  /// 업로드 검증에 쓰는 현재 데이터(기존 계좌 통화, 중복 판별 키).
  Future<ImportContext> importContext() async {
    final household = await repo.watchHousehold().first;
    final accounts = await repo.watchAccounts().first;
    final byId = {for (final a in accounts) a.id: a};
    final rows = await repo.db.getAll(
        'SELECT * FROM transactions WHERE household_id = ?', [repo.householdId]);
    final fingerprints = <String>{};
    for (final r in rows) {
      final t = Txn(r);
      final account = byId[t.accountId];
      fingerprints.add(ImportFingerprint.make(
        day: t.day,
        kind: t.kind,
        amount: t.amount,
        currency: account?.currency ?? CurrencyCode.krw,
        account: account?.name ?? '',
        content: t.content,
      ));
    }
    final names = <String, CurrencyCode>{};
    for (final a in accounts) {
      names.putIfAbsent(a.name, () => a.currency);
    }
    return ImportContext(
      baseCurrency: household.baseCurrency,
      accounts: names,
      existingFingerprints: fingerprints,
    );
  }

  /// 미리보기에서 확인한 행을 한 번의 쓰기 트랜잭션으로 저장한다.
  /// 새 계좌·분류를 만들고, 이번 업로드를 import batch 하나로 묶는다.
  Future<ImportCommitResult> commit(ImportPreview preview, {required bool includeDuplicates, required String fileName}) async {
    final rows = preview.importable
        .where((r) => includeDuplicates || !r.isDuplicate)
        .where((r) => r.day != null && r.kind != null && r.amount != null)
        .toList();
    late ImportCommitResult result;
    await repo.db.writeTransaction((tx) async {
      final now = DateTime.now().toUtc().toIso8601String();

      // 계좌: 정규화한 이름 → id.
      final accountRows = await tx.getAll(
          'SELECT id, name FROM accounts WHERE household_id = ? ORDER BY sort_order, created_at', [repo.householdId]);
      final accounts = <String, String>{};
      for (final r in accountRows) {
        accounts.putIfAbsent(ImportContext.normalizeName(r['name'] as String? ?? ''), () => r['id'] as String);
      }
      var nextOrder = (await tx.get('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM accounts WHERE household_id = ?',
          [repo.householdId]))['n'] as int;
      for (final account in preview.newAccounts) {
        final key = ImportContext.normalizeName(account.name);
        if (accounts.containsKey(key)) continue;
        final id = newId();
        await tx.execute(
          'INSERT INTO accounts (id, household_id, group_id, name, kind, currency, opening_balance, visibility, owner_id, is_hidden, sort_order, created_at, updated_at) '
          "VALUES (?, ?, NULL, ?, ?, ?, '0', 'shared', ?, 0, ?, ?, ?)",
          [id, repo.householdId, account.name, AccountKind.bank.name, account.currency.code, repo.userId, nextOrder++, now, now],
        );
        accounts[key] = id;
      }

      // 분류: 대분류는 (구분, 이름), 소분류는 (부모, 이름)으로 찾고 없으면 만든다.
      final categoryRows =
          await tx.getAll('SELECT id, parent_id, name, kind FROM categories WHERE household_id = ?', [repo.householdId]);
      final categories = [
        for (final r in categoryRows)
          (id: r['id'] as String, parentId: r['parent_id'] as String?, name: r['name'] as String? ?? '', kind: r['kind'] as String?),
      ];
      Future<void> insertCategory(String id, String? parentId, String name, TransactionKind kind, int order, String now) =>
          tx.execute(
            'INSERT INTO categories (id, household_id, parent_id, name, kind, sort_order, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [id, repo.householdId, parentId, name, kind.name, order, now],
          );

      Future<String?> category(TransactionKind kind, String name, String sub) async {
        if (name.isEmpty) return null;
        var top = categories.where((c) => c.parentId == null && c.kind == kind.name && c.name == name).firstOrNull;
        if (top == null) {
          top = (id: newId(), parentId: null, name: name, kind: kind.name);
          await insertCategory(top.id, null, name, kind, 100, now);
          categories.add(top);
        }
        if (sub.isEmpty) return top.id;
        final topId = top.id;
        var child = categories.where((c) => c.parentId == topId && c.name == sub).firstOrNull;
        if (child == null) {
          child = (id: newId(), parentId: topId, name: sub, kind: kind.name);
          await insertCategory(child.id, topId, sub, kind, 0, now);
          categories.add(child);
        }
        return child.id;
      }

      final drafts = <TxnDraft>[];
      for (final row in rows) {
        final accountId = accounts[ImportContext.normalizeName(row.account)];
        if (accountId == null) continue;
        final counter = row.counterAccount;
        drafts.add(TxnDraft(
          day: row.day!,
          kind: row.kind!,
          amount: row.amount!,
          accountId: accountId,
          counterAccountId: counter == null ? null : accounts[ImportContext.normalizeName(counter)],
          incomingAmount: row.incomingAmount,
          categoryId: await category(row.kind!, row.category, row.subcategory),
          content: row.content,
          memo: row.memo,
          tags: row.tags,
        ));
      }

      final batchId = await repo.createImportBatch(fileName, drafts.length, tx);
      for (final draft in drafts) {
        draft.importBatchId = batchId;
        await repo.saveTransaction(draft, tx: tx);
      }
      result = ImportCommitResult(batchId: batchId, count: drafts.length);
    });
    Analytics.instance.track('import_done');
    return result;
  }

  /// 업로드 되돌리기: 그 업로드로 들어온 거래를 모두 지운다(새로 만든 계좌·분류는 남긴다).
  Future<void> undo(String batchId) => repo.undoImportBatch(batchId);

  // ───────── 다운로드 ─────────

  Future<Uint8List> export(ExportFormat format, {DayRange? range}) async {
    final snap = await _snapshot();
    final rows = await repo.db.getAll(
        'SELECT * FROM transactions WHERE household_id = ? ORDER BY day_number, created_at', [repo.householdId]);
    final exportRows = <ExportRow>[];
    for (final r in rows) {
      final t = Txn(r);
      final record = snap.record(t);
      if (record == null || (range != null && !range.contains(record.day))) continue;
      final counter = snap.accountById[t.counterAccountId];
      exportRows.add(ExportRow(
        record: record,
        accountName: snap.accountById[t.accountId]?.name ?? '',
        counterAccountName: counter?.name,
        counterCurrency: counter?.currency,
        memo: t.memo,
        tags: t.tags,
        quotedRate: t.quotedRate,
        quotedRateUnit: t.quotedRateUnit,
        isTransferFee: t.feeFor != null,
        original: t.original,
        billingPending: t.billingPending,
      ));
    }
    return switch (format) {
      ExportFormat.xlsx => ExportBuilder.xlsx(rows: exportRows, baseCurrency: snap.baseCurrency, rates: snap.rateTable),
      ExportFormat.csv => ExportBuilder.csv(rows: exportRows, baseCurrency: snap.baseCurrency, rates: snap.rateTable),
    };
  }

  // ───────── 파일 저장·공유 ─────────

  static bool get isDesktop => !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// 데스크톱은 저장 대화상자, 휴대폰은 공유 시트. 저장했으면 true(취소 = false).
  static Future<bool> deliverFile(BuildContext context, Uint8List bytes, String fileName, String mimeType) async {
    if (isDesktop) {
      final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType);
      return uri != null;
    }
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    final result = await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: mimeType, name: fileName)],
      sharePositionOrigin: origin,
    ));
    return result.status == ShareResultStatus.success;
  }

  /// 파일 하나 고르기(xlsx·csv). 취소하면 null.
  static Future<({String name, Uint8List bytes})?> pickSpreadsheet() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['xlsx', 'csv', 'txt']);
    if (file == null) return null;
    return (name: file.name, bytes: await file.readAsBytes());
  }

  /// 파일 여러 개 고르기(명세서).
  static Future<List<({String name, Uint8List bytes})>> pickSpreadsheets() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx', 'csv']);
    return [for (final f in files) (name: f.name, bytes: await f.readAsBytes())];
  }
}
