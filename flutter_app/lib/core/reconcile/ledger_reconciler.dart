// Swift Reconcile/LedgerReconciler.swift 이식.
import 'package:decimal/decimal.dart';
import 'package:uuid/uuid.dart';

import '../local_day.dart';
import 'bank_statement.dart';
import 'merchant_rule.dart';

/// 가계부 쪽 한 건(대사 대상 계좌의 지출).
class LedgerEntry {
  LedgerEntry({String? id, required this.day, required this.amount, required this.content})
      : id = id ?? const Uuid().v4();

  final String id;
  final LocalDay day;
  final Decimal amount;
  final String content;

  @override
  bool operator ==(Object other) =>
      other is LedgerEntry && other.id == id && other.day == day && other.amount == amount && other.content == content;

  @override
  int get hashCode => Object.hash(id, day, amount, content);
}

enum LedgerMatchMethod {
  oneToOne,

  /// 영수증 1장을 가계부에 품목별로 나눠 적은 경우.
  subsetSum,
}

class LedgerMatch {
  const LedgerMatch({required this.bank, required this.entries, required this.method});

  final StatementRow bank;
  final List<LedgerEntry> entries;
  final LedgerMatchMethod method;
}

enum BankOnlyKind {
  /// 가맹점이 교통·식대 사전에 있음 → 아직 청구 안 한 회사 경비일 수 있음.
  companyExpenseCandidate,

  /// 개인 지출인데 가계부에 안 적음.
  missingInLedger,
}

class BankOnly {
  const BankOnly({required this.row, required this.kind, this.merchant});

  final StatementRow row;
  final BankOnlyKind kind;
  final MerchantRule? merchant;
}

enum LedgerOnlyKind {
  /// 명세서 기간 밖(정상) → 다음 명세서에서 잡힌다.
  outOfRange,

  /// 오기입 의심 → 비슷한 은행 거래를 같이 보여 준다.
  suspicious,
}

class LedgerOnly {
  const LedgerOnly({required this.entry, required this.kind, required this.similarBank});

  final LedgerEntry entry;
  final LedgerOnlyKind kind;
  final List<StatementRow> similarBank;
}

class LedgerReconciliation {
  const LedgerReconciliation({required this.matches, required this.bankOnly, required this.ledgerOnly});

  final List<LedgerMatch> matches;
  final List<BankOnly> bankOnly;
  final List<LedgerOnly> ledgerOnly;
}

/// 상계 후 남은 은행 출금(=실제 개인 지출)을 가계부 지출과 대조한다.
/// 1단계 1:1(금액 같고 ±1일) → 2단계 합산(±1일 안의 가계부 항목 중 합이 정확히 같은 부분집합) → 3단계 분류.
abstract final class LedgerReconciler {
  static LedgerReconciliation reconcile({
    required List<StatementRow> expenses,
    required List<LedgerEntry> ledger,
    required int minorUnits,
    List<MerchantRule>? merchants,
    int dayTolerance = 1,
  }) {
    final rules = merchants ?? MerchantRule.defaults;
    // 날짜 오름차순으로 돌아야 앞선 기록이 뒤의 거래를 선점하지 않는다.
    final bankRows = _stableSorted(expenses.where((r) => r.withdrawal > Decimal.zero), (a, b) {
      final c = a.day.compareTo(b.day);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    final free = _stableSorted(ledger, (a, b) {
      final c = a.day.compareTo(b.day);
      return c != 0 ? c : a.content.compareTo(b.content);
    });
    final matches = <LedgerMatch>[];
    final unmatchedBank = <StatementRow>[];

    int distance(LocalDay a, LocalDay b) => (a.dayNumber - b.dayNumber).abs();
    bool near(LedgerEntry entry, StatementRow row) => distance(entry.day, row.day) <= dayTolerance;

    for (final row in bankRows) {
      int? bestIndex;
      for (var i = 0; i < free.length; i++) {
        final e = free[i];
        if (e.amount != row.withdrawal || !near(e, row)) continue;
        // 가장 가까운 날짜, 같으면 앞의 것.
        if (bestIndex == null || distance(e.day, row.day) < distance(free[bestIndex].day, row.day)) bestIndex = i;
      }
      if (bestIndex != null) {
        matches.add(LedgerMatch(bank: row, entries: [free[bestIndex]], method: LedgerMatchMethod.oneToOne));
        free.removeAt(bestIndex);
      } else {
        unmatchedBank.add(row);
      }
    }

    final stillBank = <StatementRow>[];
    for (final row in unmatchedBank) {
      final pool = free.where((e) => near(e, row)).toList();
      final subset = pool.length >= 2 ? subsetSum(pool, target: row.withdrawal, minorUnits: minorUnits) : null;
      if (subset != null) {
        matches.add(LedgerMatch(bank: row, entries: subset, method: LedgerMatchMethod.subsetSum));
        final ids = subset.map((e) => e.id).toSet();
        free.removeWhere((e) => ids.contains(e.id));
      } else {
        stillBank.add(row);
      }
    }

    final bankOnly = stillBank.map((row) {
      final rule = MerchantRule.match(row, rules);
      return BankOnly(
        row: row,
        kind: rule?.isCompanyExpenseCandidate == true
            ? BankOnlyKind.companyExpenseCandidate
            : BankOnlyKind.missingInLedger,
        merchant: rule,
      );
    }).toList();
    final DayRange? range = bankRows.isEmpty
        ? null
        : DayRange(
            bankRows.map((r) => r.day).reduce((a, b) => b < a ? b : a),
            bankRows.map((r) => r.day).reduce((a, b) => b > a ? b : a),
          );
    final ledgerOnly = free.map((entry) {
      if (range != null && !range.contains(entry.day)) {
        return LedgerOnly(entry: entry, kind: LedgerOnlyKind.outOfRange, similarBank: const []);
      }
      final similar = _stableSorted(
        bankRows.where((r) => distance(r.day, entry.day) <= dayTolerance),
        (a, b) => (a.withdrawal - entry.amount).abs().compareTo((b.withdrawal - entry.amount).abs()),
      );
      return LedgerOnly(entry: entry, kind: LedgerOnlyKind.suspicious, similarBank: similar.take(2).toList());
    }).toList();
    return LedgerReconciliation(matches: matches, bankOnly: bankOnly, ledgerOnly: ledgerOnly);
  }

  /// 금액 DP: 도달 가능한 합 → 마지막에 더한 항목. 조합 전수조사가 아니라 개수 제한 없이 끝난다.
  static List<LedgerEntry>? subsetSum(List<LedgerEntry> items, {required Decimal target, required int minorUnits}) {
    final scale = Decimal.parse('1${'0' * minorUnits}');
    int units(Decimal value) => (value * scale).round().toBigInt().toInt();
    final goal = units(target);
    if (goal <= 0) return null;
    final values = items.map((e) => units(e.amount)).toList();
    final parent = <int, (int previous, int item)>{0: (-1, -1)};
    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      if (!(value > 0 && value <= goal)) continue;
      final sums = parent.keys.toList()..sort((a, b) => b.compareTo(a));
      for (final sum in sums) {
        final next = sum + value;
        if (next <= goal && !parent.containsKey(next)) parent[next] = (sum, index);
      }
      if (parent.containsKey(goal)) break;
    }
    if (!parent.containsKey(goal)) return null;
    final result = <LedgerEntry>[];
    var cursor = goal;
    while (cursor != 0) {
      final step = parent[cursor];
      if (step == null) break;
      result.add(items[step.$2]);
      cursor = step.$1;
    }
    return _stableSorted(result, (a, b) => b.amount.compareTo(a.amount));
  }
}

/// Swift sort 처럼 같은 값의 순서를 유지하는 정렬(Dart List.sort 는 안정 정렬이 아니다).
List<T> _stableSorted<T>(Iterable<T> items, int Function(T, T) compare) {
  final indexed = items.toList().asMap().entries.toList()
    ..sort((x, y) {
      final c = compare(x.value, y.value);
      return c != 0 ? c : x.key.compareTo(y.key);
    });
  return indexed.map((e) => e.value).toList();
}
