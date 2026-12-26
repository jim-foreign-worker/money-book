import 'package:decimal/decimal.dart';

import '../core/currency_code.dart';
import '../core/local_day.dart';
import '../core/records.dart';
import 'ledger_snapshot.dart';
import 'models.dart';

/// 최근 사용을 보는 기간(일). 자주 쓰는 계좌와 오래 안 쓴 계좌를 같은 기준으로 본다.
const accountUsageWindowDays = 90;

/// 새 거래에 미리 넣을 자주 쓰는 계좌. [currency] 를 주면 그 통화 계좌에서만 고르고, 없으면 null.
/// 최근 90일에 같은 구분(지출·수입·이체)으로 가장 많이 쓴 계좌 → 전체 기간 같은 구분 → 전체 기간 모든 구분 → 화면 순서 첫 계좌.
/// 함께 쓰는 가계부에서는 기간마다 내가 입력한 거래를 먼저 보고, 없을 때만 가족의 거래까지 센다.
/// 자동으로 기록된 거래(고정 지출, 이체 수수료)는 사용자가 고른 것이 아니라서 세지 않는다.
String? frequentAccountId(
  LedgerSnapshot snap,
  List<Txn> items, {
  required TransactionKind kind,
  required LocalDay today,
  required String userId,
  CurrencyCode? currency,
}) {
  final candidates = snap.accounts
      .where((a) => !a.isHidden && a.canEdit(userId) && (currency == null || a.currency == currency))
      .toList();
  if (candidates.isEmpty) return null;
  final manual = items.where((t) => t.recurringKey == null && t.feeFor == null).toList();
  bool recent(Txn t) => t.day <= today && t.day.dayNumber > today.dayNumber - accountUsageWindowDays;
  bool mine(Txn t) => t.createdBy == userId;
  for (final test in <bool Function(Txn)>[
    (t) => mine(t) && t.kind == kind && recent(t),
    (t) => mine(t) && t.kind == kind,
    (t) => t.kind == kind && recent(t),
    (t) => t.kind == kind,
    mine,
    (t) => true,
  ]) {
    final count = <String, int>{}, last = <String, int>{};
    for (final t in manual.where(test)) {
      count[t.accountId] = (count[t.accountId] ?? 0) + 1;
      if (t.day.dayNumber > (last[t.accountId] ?? -1 << 31)) last[t.accountId] = t.day.dayNumber;
    }
    Account? best;
    for (final a in candidates) {
      final n = count[a.id];
      if (n == null) continue;
      final m = best == null ? 0 : count[best.id]!;
      // 횟수가 같으면 더 최근에 쓴 계좌.
      if (n > m || (n == m && last[a.id]! > last[best!.id]!)) best = a;
    }
    if (best != null) return best.id;
  }
  return candidates.first.id;
}

/// 오래 안 쓴 계좌 한 줄: 마지막 거래일(없으면 null)과 잔액.
class UnusedAccount {
  const UnusedAccount(this.account, this.lastUsed, this.balance);
  final Account account;
  final LocalDay? lastUsed;
  final Decimal balance;
}

/// 숨기기를 권할 만한 계좌: 90일 넘게 거래가 없는, 숨기지 않은 계좌.
/// 가계부를 쓴 지 90일이 안 됐으면 아직 알 수 없으므로 비운다. 오늘 만든 계좌, 다른 사람의 개인 계좌,
/// 쓰는 카드의 결제 계좌와 켜진 고정 지출의 계좌([recurringAccountIds])는 뺀다.
List<UnusedAccount> unusedAccounts(
  LedgerSnapshot snap,
  List<Txn> items,
  Map<String, Decimal> balances, {
  required LocalDay today,
  required String userId,
  Set<String> recurringAccountIds = const {},
}) {
  final cutoff = today.dayNumber - accountUsageWindowDays;
  if (!items.any((t) => t.day.dayNumber <= cutoff)) return const [];
  final last = <String, LocalDay>{};
  for (final t in items) {
    for (final id in [t.accountId, ?t.counterAccountId]) {
      final old = last[id];
      if (old == null || old < t.day) last[id] = t.day;
    }
  }
  bool stale(Account a) => (last[a.id]?.dayNumber ?? cutoff) <= cutoff;
  bool createdToday(Account a) {
    final at = DateTime.tryParse(a.createdAt);
    return at != null && LocalDay.fromDateTime(at.toLocal()) >= today;
  }

  final needed = {
    ...recurringAccountIds,
    for (final a in snap.accounts)
      if (!a.isHidden && !stale(a)) ?a.paymentAccountId,
  };
  return [
    for (final a in snap.accounts)
      if (!a.isHidden && a.canEdit(userId) && stale(a) && !needed.contains(a.id) && !createdToday(a))
        UnusedAccount(a, last[a.id], balances[a.id] ?? a.openingBalance),
  ];
}
