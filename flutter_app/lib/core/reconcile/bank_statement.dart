// Swift Reconcile/BankStatement.swift 이식.
import 'package:decimal/decimal.dart';

import '../decimal_text.dart';
import '../local_day.dart';
import 'statement_validation.dart';

/// 은행 명세서 한 행. 금액은 모두 양수(출금·입금 중 하나만 0이 아님).
class StatementRow {
  StatementRow({
    required this.id,
    required this.postedDay,
    LocalDay? tradeDay,
    this.counterparty = '',
    required this.detail,
    this.reference = '',
    Decimal? withdrawal,
    Decimal? deposit,
    this.balance,
  })  : tradeDay = tradeDay ?? StatementRow.tradeDayIn(detail),
        withdrawal = withdrawal ?? Decimal.zero,
        deposit = deposit ?? Decimal.zero;

  const StatementRow._raw({
    required this.id,
    required this.postedDay,
    required this.tradeDay,
    required this.counterparty,
    required this.detail,
    required this.reference,
    required this.withdrawal,
    required this.deposit,
    required this.balance,
  });

  /// 명세서 안의 순번(0부터, 시간 순).
  final int id;

  /// 기표일(은행 처리일, 실제 거래 다음 영업일일 수 있음).
  final LocalDay postedDay;

  /// 상세내용의 'NGAY dd/mm/yyyy'(실거래일). 없으면 null.
  final LocalDay? tradeDay;
  final String counterparty;
  final String detail;

  /// 거래번호(FT…, 정산 입금은 \BNK, 매입취소는 \TTT 접미).
  final String reference;
  final Decimal withdrawal;
  final Decimal deposit;

  /// 은행이 찍은 행 잔액.
  final Decimal? balance;

  /// 값 일부만 바꾼 사본(Swift 의 `var` 수정 대용). tradeDay 는 그대로 유지한다.
  StatementRow copyWith({int? id, Decimal? withdrawal, Decimal? deposit}) => StatementRow._raw(
        id: id ?? this.id,
        postedDay: postedDay,
        tradeDay: tradeDay,
        counterparty: counterparty,
        detail: detail,
        reference: reference,
        withdrawal: withdrawal ?? this.withdrawal,
        deposit: deposit ?? this.deposit,
        balance: balance,
      );

  /// 대조에 쓰는 날짜: 실거래일이 있으면 그 날, 없으면 기표일.
  LocalDay get day => tradeDay ?? postedDay;
  Decimal get amount => deposit - withdrawal;
  bool get isWithdrawal => withdrawal > Decimal.zero;

  /// '\BNK', '\TTT' 같은 접미를 뗀 거래번호.
  String get baseReference {
    final parts = reference.split('\\').where((p) => p.isNotEmpty);
    return trimSpaces(parts.isEmpty ? '' : parts.first);
  }

  static final _tradeDayPattern = RegExp(r'NGAY\s*(\d{1,2})/(\d{1,2})/(\d{4})');

  static LocalDay? tradeDayIn(String detail) {
    final m = _tradeDayPattern.firstMatch(detail.toUpperCase());
    if (m == null) return null;
    return LocalDay.of(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  }

  @override
  bool operator ==(Object other) =>
      other is StatementRow &&
      other.id == id &&
      other.postedDay == postedDay &&
      other.tradeDay == tradeDay &&
      other.counterparty == counterparty &&
      other.detail == detail &&
      other.reference == reference &&
      other.withdrawal == withdrawal &&
      other.deposit == deposit &&
      other.balance == balance;

  @override
  int get hashCode =>
      Object.hash(id, postedDay, tradeDay, counterparty, detail, reference, withdrawal, deposit, balance);

  @override
  String toString() => 'StatementRow($id, $postedDay, $detail, -$withdrawal +$deposit)';
}

/// Swift `.whitespaces`(줄바꿈 제외 공백)만 양끝에서 자른다.
String trimSpaces(String s) => s.replaceAll(RegExp(r'^[^\S\r\n]+|[^\S\r\n]+$'), '');

class BankStatement {
  BankStatement({this.fileName = '', required this.opening, required this.rows, this.declaredPeriod});

  final String fileName;
  final Decimal opening;
  final List<StatementRow> rows;

  /// 파일이 주장하는 기간(파일명·머리말). 실제 행 날짜와 다를 수 있다(V3 사례).
  final DayRange? declaredPeriod;

  Decimal get totalDeposit => rows.fold(Decimal.zero, (sum, r) => sum + r.deposit);
  Decimal get totalWithdrawal => rows.fold(Decimal.zero, (sum, r) => sum + r.withdrawal);

  /// 기말잔액: 마지막 행의 은행 잔액, 없으면 계산값.
  Decimal get closing => (rows.isEmpty ? null : rows.last.balance) ?? (opening + totalDeposit - totalWithdrawal);

  LocalDay? get firstDay =>
      rows.isEmpty ? null : rows.map((r) => r.postedDay).reduce((a, b) => b < a ? b : a);
  LocalDay? get lastDay =>
      rows.isEmpty ? null : rows.map((r) => r.postedDay).reduce((a, b) => b > a ? b : a);

  /// 여러 명세서를 기간 순으로 잇고, 거래번호가 같은 행(중복 파일)은 한 번만 넣는다.
  /// (Swift 는 RefundOffsetter.swift 의 extension 에 있다.)
  static BankStatement? merged(List<BankStatement> statements) {
    final sorted = StatementValidator.sortedByFirstDay(statements);
    if (sorted.isEmpty) return null;
    final seen = <String>{};
    final rows = <StatementRow>[];
    for (final statement in sorted) {
      for (final row in statement.rows) {
        if (seen.add(StatementValidator.rowKey(row))) rows.add(row.copyWith(id: rows.length));
      }
    }
    return BankStatement(
        fileName: sorted.map((s) => s.fileName).join(', '), opening: sorted.first.opening, rows: rows);
  }
}

enum StatementParseError implements Exception {
  noTransactions,
  noOpeningBalance;

  String get errorDescription => switch (this) {
        StatementParseError.noTransactions => '명세서에서 거래 행을 찾지 못했습니다.',
        StatementParseError.noOpeningBalance => '명세서에서 기초잔액(Opening balance)을 찾지 못했습니다.',
      };

  @override
  String toString() => errorDescription;
}

/// Techcombank 'SaoKeTK_*.xlsx' 첫 시트. 열 위치는 1부터 센 2·7·12·18·22·32·38·43열로 고정이다.
/// 거래는 보통 33행부터지만, 행 번호에 기대지 않고 2열이 dd/mm/yyyy인 행을 거래로 읽는다.
abstract final class TechcombankStatementParser {
  static const _posted = 1;
  static const _counterparty = 6;
  // ignore: unused_field
  static const _bank = 11;
  static const _detail = 17;
  static const _reference = 21;
  static const _withdrawal = 31;
  static const _deposit = 37;
  static const _balance = 42;

  static bool _isOpeningLabel(String s) => s.contains('Opening balance') || s.contains('Số dư đầu kỳ');

  static bool looksLike(List<List<String>> table) =>
      table.take(40).any((row) => row.any(_isOpeningLabel));

  /// 거래 행이나 기초잔액이 없으면 [StatementParseError] 를 던진다.
  static BankStatement parse({required List<List<String>> table, String fileName = ''}) {
    final opening = openingBalance(table);
    if (opening == null) throw StatementParseError.noOpeningBalance;
    final rows = <StatementRow>[];
    for (final line in table) {
      String cell(int i) => i < line.length ? line[i].trim() : '';
      final posted = ddmmyyyy(cell(_posted));
      if (posted == null) continue;
      final withdrawal = amount(cell(_withdrawal));
      final deposit = amount(cell(_deposit));
      if (withdrawal == Decimal.zero && deposit == Decimal.zero) continue;
      rows.add(StatementRow(
        id: rows.length,
        postedDay: posted,
        counterparty: cell(_counterparty),
        detail: cell(_detail),
        reference: cell(_reference),
        withdrawal: withdrawal,
        deposit: deposit,
        balance: DecimalText.parseAmount(cell(_balance)),
      ));
    }
    if (rows.isEmpty) throw StatementParseError.noTransactions;
    return BankStatement(
        fileName: fileName, opening: opening, rows: rows, declaredPeriod: declaredPeriod(fileName: fileName));
  }

  /// 'Số dư đầu kỳ / Opening balance' 라벨 행에서 라벨 뒤 첫 숫자.
  static Decimal? openingBalance(List<List<String>> table) {
    for (final row in table) {
      final labelIndex = row.indexWhere(_isOpeningLabel);
      if (labelIndex < 0) continue;
      for (final cell in row.skip(labelIndex + 1)) {
        final value = DecimalText.parseAmount(cell);
        if (value != null) return value;
      }
    }
    return null;
  }

  static final _periodPattern = RegExp(r'(\d{2})(\d{2})(\d{4})_(\d{2})(\d{2})(\d{4})');

  /// 'SaoKeTK_24112026_30112026' → 2026-11-24...2026-11-30 (파일이 주장하는 기간일 뿐이다).
  static DayRange? declaredPeriod({required String fileName}) {
    final m = _periodPattern.firstMatch(fileName);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i)!);
    final a = LocalDay.of(g(3), g(2), g(1));
    final b = LocalDay.of(g(6), g(5), g(4));
    if (a == null || b == null || !(a <= b)) return null;
    return DayRange(a, b);
  }

  static final _ddmmyyyyPattern = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})(\s.*)?$');

  static LocalDay? ddmmyyyy(String text) {
    final m = _ddmmyyyyPattern.firstMatch(text);
    if (m == null) return null;
    return LocalDay.of(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  }

  static Decimal amount(String text) {
    if (text.isEmpty || text.toLowerCase() == 'none') return Decimal.zero;
    return (DecimalText.parseAmount(text) ?? Decimal.zero).abs();
  }
}
