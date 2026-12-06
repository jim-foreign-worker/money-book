// Swift Reconcile/StatementValidation.swift 이식.
import 'package:decimal/decimal.dart';

import '../local_day.dart';
import 'bank_statement.dart';

/// V1: 행마다 직전잔액 + 입금 − 출금 == 행 잔액. 깨지면 명세서에 거래가 빠진 것이다.
class ChainBreak {
  const ChainBreak({
    required this.fileName,
    required this.rowID,
    required this.day,
    required this.expected,
    required this.actual,
  });

  final String fileName;
  final int rowID;
  final LocalDay day;
  final Decimal expected;
  final Decimal actual;

  /// actual − expected. 음수면 빠진 출금, 양수면 빠진 입금.
  Decimal get gap => actual - expected;

  @override
  bool operator ==(Object other) =>
      other is ChainBreak &&
      other.fileName == fileName &&
      other.rowID == rowID &&
      other.day == day &&
      other.expected == expected &&
      other.actual == actual;

  @override
  int get hashCode => Object.hash(fileName, rowID, day, expected, actual);
}

enum StatementGapKind {
  /// 기간을 덮는 명세서가 없다 → 그 기간 명세서를 받으면 해결.
  missingFile,

  /// 기간은 덮는데 행이 없다 → 은행 문의 필요.
  statementDefect,
}

/// V2: 연속한 두 명세서 사이의 공백.
class StatementGap {
  const StatementGap({
    required this.kind,
    required this.afterFile,
    required this.beforeFile,
    required this.from,
    required this.to,
    required this.jump,
  });

  final StatementGapKind kind;
  final String afterFile;
  final String beforeFile;
  final LocalDay from;
  final LocalDay to;

  /// 뒤 기초잔액 − 앞 기말잔액.
  final Decimal jump;
}

/// V3: 이미 올린 거래번호와 비교한 결과.
class DuplicateCheck {
  const DuplicateCheck({required this.fileName, required this.newCount, required this.duplicateCount});

  final String fileName;
  final int newCount;
  final int duplicateCount;
  bool get isFullDuplicate => newCount == 0 && duplicateCount > 0;
}

abstract final class StatementValidator {
  static List<ChainBreak> chainBreaks(BankStatement statement) {
    final breaks = <ChainBreak>[];
    var previous = statement.opening;
    for (final row in statement.rows) {
      final expected = previous + row.deposit - row.withdrawal;
      final actual = row.balance;
      if (actual != null) {
        if (actual != expected) {
          breaks.add(ChainBreak(
              fileName: statement.fileName, rowID: row.id, day: row.postedDay, expected: expected, actual: actual));
        }
        previous = actual; // 다음 행은 은행 잔액에서 다시 시작해 깨진 곳만 짚는다
      } else {
        previous = expected;
      }
    }
    return breaks;
  }

  /// 명세서들을 기간 순으로 놓고 앞 기말잔액 == 뒤 기초잔액인지 본다.
  static List<StatementGap> gaps(List<BankStatement> statements) {
    final sorted = sortedByFirstDay(statements);
    final result = <StatementGap>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      final a = sorted[i], b = sorted[i + 1];
      if (a.closing == b.opening) continue;
      final from = a.declaredPeriod?.upperBound ?? a.lastDay!;
      final to = b.declaredPeriod?.lowerBound ?? b.firstDay!;
      // 앞 파일이 주장한 기간과 뒤 파일 기간이 이어져 있으면(빈 날이 없으면) 파일은 있는데 행이 빠진 것.
      final covered = a.declaredPeriod != null && b.declaredPeriod != null && to <= from.addingDays(1);
      result.add(StatementGap(
        kind: covered ? StatementGapKind.statementDefect : StatementGapKind.missingFile,
        afterFile: a.fileName,
        beforeFile: b.fileName,
        from: a.lastDay!,
        to: b.firstDay!,
        jump: b.opening - a.closing,
      ));
    }
    return result;
  }

  /// 행이 있는 명세서만 첫 날짜 순으로(같으면 원래 순서) 정렬한다.
  static List<BankStatement> sortedByFirstDay(List<BankStatement> statements) {
    final indexed = statements.where((s) => s.firstDay != null).toList().asMap().entries.toList()
      ..sort((x, y) {
        final c = x.value.firstDay!.compareTo(y.value.firstDay!);
        return c != 0 ? c : x.key.compareTo(y.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  /// 거래번호가 없는 행은 날짜·금액·내용으로 키를 만든다.
  static String rowKey(StatementRow row) => row.reference.isEmpty
      ? '${row.postedDay.iso}|${row.withdrawal}|${row.deposit}|${row.detail}'
      : row.reference;

  static DuplicateCheck duplicates(BankStatement statement, {required Set<String> known}) {
    final keys = statement.rows.map(rowKey).toList();
    final dup = keys.where(known.contains).length;
    return DuplicateCheck(fileName: statement.fileName, newCount: keys.length - dup, duplicateCount: dup);
  }
}
