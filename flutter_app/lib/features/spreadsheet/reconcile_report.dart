import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/currency_code.dart';
import '../../core/decimal_text.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/reconcile/bank_statement.dart';
import '../../core/reconcile/ledger_reconciler.dart';
import '../../core/reconcile/merchant_rule.dart';
import '../../core/reconcile/refund_offsetter.dart';
import '../../core/reconcile/statement_validation.dart';

/// 대사 경고 한 줄. 문구는 tr() 키 + 인자로 두고 화면에서 번역한다(인자의 [Money] 는 화면에서 형식화).
class ReconcileWarning {
  const ReconcileWarning(this.key, this.args, {required this.isBlocking});

  final String key;
  final List<Object> args;
  final bool isBlocking;
}

/// 지원하지 않는 명세서 파일.
class UnsupportedStatementError implements Exception {
  const UnsupportedStatementError(this.fileName);

  final String fileName;
  static const messageKey = '%@: 지원하는 명세서 형식이 아닙니다(Techcombank SaoKeTK_*.xlsx).';

  @override
  String toString() => messageKey.replaceFirst('%@', fileName);
}

/// 한 번의 대사 결과(화면 표시용). Swift `ReconcileReport` 이식.
class ReconcileReport {
  const ReconcileReport({
    required this.fileNames,
    required this.currency,
    required this.warnings,
    required this.isBlocked,
    this.offset,
    this.ledger,
    required this.references,
  });

  final String fileNames;
  final CurrencyCode currency;
  final List<ReconcileWarning> warnings;
  final bool isBlocked;
  final OffsetResult? offset;
  final LedgerReconciliation? ledger;
  final Set<String> references;

  static ReconcileReport make({
    required List<BankStatement> statements,
    required CurrencyCode currency,
    required List<LedgerEntry> expenses,
    required List<MerchantRule> rules,
    required Set<String> knownReferences,
    LocalDay? today,
  }) {
    Money m(Decimal v) => Money(v, currency);
    final warnings = <ReconcileWarning>[];
    final fileNames = statements.map((s) => s.fileName).join(', ');

    final breaks = statements.expand(StatementValidator.chainBreaks).toList();
    for (final b in breaks) {
      warnings.add(ReconcileWarning('%@ %@: 명세서에 거래가 빠졌습니다(잔액 %@ 차이). 은행 문의가 필요합니다.',
          [b.fileName, b.day.iso, m(b.gap)], isBlocking: true));
    }
    for (final gap in StatementValidator.gaps(statements)) {
      warnings.add(ReconcileWarning(
        gap.kind == StatementGapKind.missingFile
            ? '%@~%@ 명세서가 없습니다(잔액 %@ 점프). 그 기간 명세서를 받으면 해결됩니다.'
            : '%@~%@: 명세서 기간 안인데 거래 행이 없습니다(잔액 %@ 점프). 은행 문의가 필요합니다.',
        [gap.from.iso, gap.to.iso, m(gap.jump)],
        isBlocking: false,
      ));
    }
    final seen = {...knownReferences};
    for (final statement in statements) {
      if (StatementValidator.duplicates(statement, known: seen).isFullDuplicate) {
        warnings.add(ReconcileWarning('%@: 이미 확인한 거래뿐입니다(새 거래 0건).', [statement.fileName], isBlocking: false));
      }
      seen.addAll(statement.rows.map(StatementValidator.rowKey));
    }

    final merged = breaks.isEmpty ? BankStatement.merged(statements) : null;
    if (merged == null) {
      return ReconcileReport(
          fileNames: fileNames, currency: currency, warnings: warnings, isBlocked: breaks.isNotEmpty, references: seen);
    }

    // 여러 파일 사이에 공백이 있으면 합친 잔액은 맞지 않으므로 마지막 파일 기말잔액으로 비교한다.
    var offset = RefundOffsetter.offset(merged);
    final withRows = statements.where((s) => s.firstDay != null).toList();
    if (withRows.isNotEmpty) {
      LocalDay end(BankStatement s) => s.lastDay ?? s.firstDay!;
      final last = withRows.reduce((a, b) => end(b) > end(a) ? b : a);
      offset = OffsetResult(
        opening: offset.opening,
        lines: offset.lines,
        pairs: offset.pairs,
        unmatchedRefunds: offset.unmatchedRefunds,
        bankClosing: last.closing,
      );
    }
    for (final refund in offset.unmatchedRefunds) {
      warnings.add(ReconcileWarning('환불 %@ (%@)의 원 결제를 못 찾았습니다.', [m(refund.deposit), refund.day.iso], isBlocking: false));
    }
    if (offset.difference != Decimal.zero) {
      warnings.add(ReconcileWarning('정리 후 잔액이 은행 기말잔액과 %@ 다릅니다.', [m(offset.difference)], isBlocking: true));
    }

    final firstDay = merged.firstDay ?? today ?? LocalDay.today();
    // 명세서 시작 전 기록은 대조 대상이 아니다(이미 지난 기간). 끝난 뒤 기록은 '기간 밖'으로 보여 준다.
    final ledger = LedgerReconciler.reconcile(
      expenses: offset.expenses.map((l) => l.row).toList(),
      ledger: expenses.where((e) => e.day >= firstDay.addingDays(-1)).toList(),
      minorUnits: currency.minorUnits,
      merchants: rules,
    );
    return ReconcileReport(
      fileNames: fileNames,
      currency: currency,
      warnings: warnings,
      isBlocked: false,
      offset: offset,
      ledger: ledger,
      references: seen,
    );
  }
}

/// 검증 기록: 「11/13까지 17,116,711로 확인됨」을 남기고 다음엔 그 뒤부터 본다. 기기 설정에 계좌별로 둔다.
class Checkpoint {
  const Checkpoint({required this.day, required this.balance});

  final LocalDay day;
  final Decimal balance;

  static String _key(String accountId) => 'reconcile.checkpoint.$accountId';
  static String _refsKey(String accountId) => 'reconcile.refs.$accountId';

  static Future<Checkpoint?> load(String accountId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(accountId));
    if (raw == null) return null;
    try {
      final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final day = LocalDay.tryParseIso(json['day'] as String);
      final balance = DecimalText.decode(json['balance'] as String);
      if (day == null || balance == null) return null;
      return Checkpoint(day: day, balance: balance);
    } catch (_) {
      return null;
    }
  }

  static Future<Set<String>> knownReferences(String accountId) async =>
      ((await SharedPreferences.getInstance()).getStringList(_refsKey(accountId)) ?? const []).toSet();

  static Future<void> save(String accountId, Checkpoint checkpoint, {required Set<String> references}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key(accountId), jsonEncode({'day': checkpoint.day.iso, 'balance': DecimalText.encode(checkpoint.balance)}));
    await prefs.setStringList(_refsKey(accountId), references.toList());
  }
}

/// 가맹점 분류 사전 저장(기기 설정). 저장한 적 없으면 기본값.
abstract final class MerchantRuleStore {
  static const _key = 'merchantRules';

  static Future<List<MerchantRule>> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return MerchantRule.defaults;
    try {
      return [for (final item in jsonDecode(raw) as List) MerchantRule.fromJson((item as Map).cast<String, Object?>())];
    } catch (_) {
      return MerchantRule.defaults;
    }
  }

  static Future<void> save(List<MerchantRule> rules) async =>
      (await SharedPreferences.getInstance()).setString(_key, jsonEncode([for (final r in rules) r.toJson()]));
}
