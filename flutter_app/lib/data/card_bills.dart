import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ledger/card_billing.dart';
import '../core/local_day.dart';
import '../core/records.dart';
import 'ledger_snapshot.dart';
import 'models.dart';
import 'providers.dart';
import 'repository.dart';

/// 결제 계좌 잔액 부족을 미리 알리는 기간(결제일 며칠 전부터).
const cardShortfallWarningDays = 7;

/// 카드 대금 하나의 예정: 언제, 얼마, 어느 계좌에서, 그 계좌에 돈이 모자라는지.
class CardBillOutlook {
  CardBillOutlook({required this.card, required this.statement, required this.amount, this.payment, this.shortfall});

  final Account card;
  final CardStatement statement;

  /// 결제일에 낼 금액([amountDue]: 지출 − 환불 − 선결제), 카드 통화.
  final Decimal amount;

  /// 대금이 빠질 계좌. 정하지 않았으면 null.
  final Account? payment;

  /// 결제일까지 결제 계좌에서 빠질 카드 대금을 다 합쳤을 때 모자라는 금액. 모자라지 않거나 알 수 없으면 null.
  final Decimal? shortfall;
}

/// 카드에서 기간 안의, 아직 갚지 않은 사용 내역의 합(지출 − 환불·캐시백). [redoing] 은 [amountDue] 와 같다.
Decimal unpaidInStatement(Account card, CardStatement s, Iterable<Txn> txns, {String? redoing}) {
  var total = Decimal.zero;
  for (final t in txns) {
    if (t.accountId != card.id || t.settledBy != redoing || !s.covers(t.day)) continue;
    if (t.kind == TransactionKind.expense) total += t.amount;
    if (t.kind == TransactionKind.income) total -= t.amount;
  }
  return total;
}

/// 결제일에 결제 계좌에서 빠질 금액: 기간의 안 갚은 내역에서, 내역을 고르지 않고 미리 갚은 돈을 뺀다.
///
/// 내역을 골라 갚은 선결제는 그 내역이 이미 빠져 있다. 금액만 갚은 선결제나 손으로 적은 은행 → 카드 이체는
/// 어느 내역의 것인지 모르므로 두 가지로 본다: (1) 지난 결제일 뒤 ~ 이번 결제일에 들어온 이체를 뺀 금액,
/// (2) 카드에 실제로 남은 빚을 넘지 않는 금액. 지난 대금을 하루이틀 늦게 적었거나(1이 틀림) 시작 잔액을
/// 넣지 않은(2가 틀림) 카드에서 대금이 사라지지 않게 둘 중 큰 쪽을 쓴다. [txns] 에는 이 카드의 모든 거래가 있어야 한다.
///
/// [redoing]: 이미 기록한 자동 이체의 id. 그 이체를 기록하기 직전으로 되돌려 금액을 다시 계산한다
/// (그 이체는 없던 것으로, 그 이체로 갚은 내역은 안 갚은 것으로, 그 뒤에 늦게 적은 이 기간의 내역은 빼고 본다).
Decimal amountDue(Account card, CardStatement s, Iterable<Txn> txns, {String? redoing}) {
  final total = unpaidInStatement(card, s, txns, redoing: redoing);
  if (total <= Decimal.zero) return total;
  final previousPay = card.billing!.payDateIn(s.payDate.yearMonth.previous);
  final settling = {for (final t in txns) ?t.settledBy};
  var prepaid = Decimal.zero;
  var owed = -card.openingBalance;
  for (final t in txns) {
    if (redoing != null && (t.id == redoing || (t.settledBy == null && t.kind != TransactionKind.transfer && s.covers(t.day)))) continue;
    if (t.kind == TransactionKind.transfer) {
      if (t.day > s.payDate) continue;
      if (t.accountId == card.id) owed += t.amount;
      if (t.counterAccountId == card.id) {
        final paid = t.incomingAmount ?? t.amount;
        owed -= paid;
        if (t.day > previousPay && !settling.contains(t.id)) prepaid += paid;
      }
    } else if (t.accountId == card.id && t.day <= s.to) {
      owed += t.kind == TransactionKind.expense ? t.amount : -t.amount;
    }
  }
  final afterPrepaid = total - prepaid;
  final capped = owed < total ? owed : total;
  final due = afterPrepaid > capped ? afterPrepaid : capped;
  return due > Decimal.zero ? due : Decimal.zero;
}

/// 오늘 날짜. 켜 둔 채 날이 바뀌면 HomeShell 이 [TodayNotifier.refresh] 로 바꾼다(결제일 7일 안에 든 대금을 알아챈다).
final todayProvider = NotifierProvider<TodayNotifier, LocalDay>(TodayNotifier.new);

class TodayNotifier extends Notifier<LocalDay> {
  @override
  LocalDay build() => LocalDay.today();

  void refresh() {
    final today = LocalDay.today();
    if (today != state) state = today;
  }
}

/// 결제 계좌 잔액이 다가오는 카드 대금보다 적은 대금들(휴대폰 알림). 아직 읽는 중이면 null
/// (빈 목록과 구별해야 읽는 동안 띄워 둔 알림을 거두지 않는다).
final cardShortfallsProvider = Provider<List<CardBillOutlook>?>((ref) {
  final snap = ref.watch(snapshotProvider).value;
  final txns = ref.watch(allTransactionsProvider).value;
  final today = ref.watch(todayProvider);
  if (snap == null || txns == null) return null;
  return [for (final b in cardBillOutlooks(snap, txns, snap.balances(txns), today)) if (b.shortfall != null) b];
});

/// 결제 계좌 잔액이 다가오는 카드 대금보다 적은 카드가 있나(자산 탭에 점을 찍는다).
final cardShortfallProvider = Provider<bool>((ref) => ref.watch(cardShortfallsProvider)?.isNotEmpty ?? false);

/// 결제일·마감일을 정한 신용카드마다 다음 대금. 결제일이 가까운 것부터.
///
/// 오늘이 결제일인데 이미 갚아 남은 금액이 없으면 그다음 대금을 보여 준다.
/// 잔액 부족은 결제일이 [cardShortfallWarningDays]일 안에 오는 대금만 본다. 같은 계좌에서 빠지는 카드가 여럿이면
/// 결제일 순으로 쌓아서 본다. 통화가 다른 계좌, 원래 마이너스로 쓰는 계좌(마이너스 통장)는 보지 않는다.
List<CardBillOutlook> cardBillOutlooks(LedgerSnapshot snap, List<Txn> txns, Map<String, Decimal> balances, LocalDay today) {
  final bills = <(Account, CardStatement, Decimal)>[];
  for (final card in snap.accounts) {
    final billing = card.billing;
    if (card.kind != AccountKind.creditCard || card.isHidden || billing == null) continue;
    var s = billing.nextStatement(today);
    var amount = amountDue(card, s, txns);
    if (s.payDate == today && amount <= Decimal.zero) {
      s = billing.nextStatement(today.addingDays(1));
      amount = amountDue(card, s, txns);
    }
    bills.add((card, s, amount));
  }
  bills.sort((a, b) => a.$2.payDate.compareTo(b.$2.payDate));

  final owed = <String, Decimal>{};
  return [
    for (final (card, s, amount) in bills)
      () {
        final payment = card.paymentAccountId == null ? null : snap.accountById[card.paymentAccountId];
        Decimal? shortfall;
        final soon = s.payDate.dayNumber - today.dayNumber <= cardShortfallWarningDays;
        if (payment != null && soon && amount > Decimal.zero && payment.currency == card.currency &&
            payment.kind != AccountKind.overdraft) {
          final total = (owed[payment.id] ?? Decimal.zero) + amount;
          owed[payment.id] = total;
          final balance = balances[payment.id] ?? payment.openingBalance;
          if (balance < total) shortfall = total - balance;
        }
        return CardBillOutlook(card: card, statement: s, amount: amount, payment: payment, shortfall: shortfall);
      }(),
  ];
}

/// 결제일 자동 기록: 켜 둔 카드마다, 켠 뒤로 지난 결제일의 대금을 결제 계좌 → 카드 이체로 기록하고
/// 그 기간 내역을 "갚음"으로 표시한다. 지운 기록은 다시 만들지 않는다(어디까지 했는지 카드에 적어 둔다).
/// 두 기기가 동기화 전에 각자 만들어도 같은 id 라 한 행이 된다. 통화가 다른 결제 계좌는 기록하지 않는다.
Future<int> generateCardPayments(LedgerRepository repo, {LocalDay? today}) async {
  final now = today ?? LocalDay.today();
  var created = 0;
  await repo.db.writeTransaction((tx) async {
    final cards = (await tx.getAll(
      "SELECT * FROM accounts WHERE household_id = ? AND kind = 'creditCard' AND auto_pay_after IS NOT NULL "
      'AND pay_day IS NOT NULL AND close_day IS NOT NULL AND payment_account_id IS NOT NULL',
      [repo.householdId],
    ))
        .map(Account.new);
    for (final card in cards) {
      if (!card.canEdit(repo.userId)) continue;
      final paymentRow = await tx.getOptional('SELECT * FROM accounts WHERE id = ?', [card.paymentAccountId]);
      if (paymentRow == null || Account(paymentRow).currency != card.currency) continue;
      var last = card.autoPayAfter!;
      for (final s in card.billing!.statementsDue(after: LocalDay.fromDayNumber(last), through: now)) {
        last = s.payDate.dayNumber;
        final key = 'card:${card.id}:${s.payDate.dayNumber}';
        if (await tx.getOptional('SELECT 1 FROM transactions WHERE recurring_key = ?', [key]) != null) continue;
        final txns = (await tx.getAll('SELECT * FROM transactions WHERE account_id = ? OR counter_account_id = ?', [card.id, card.id]))
            .map(Txn.new)
            .toList();
        final total = amountDue(card, s, txns);
        if (total <= Decimal.zero) continue;
        final id = await repo.saveTransaction(
          TxnDraft(
            day: s.payDate,
            kind: TransactionKind.transfer,
            amount: total,
            accountId: card.paymentAccountId!,
            counterAccountId: card.id,
            recurringKey: key,
          ),
          insertId: stableId(key),
          tx: tx,
        );
        for (final c in txns) {
          if (c.accountId != card.id || c.kind == TransactionKind.transfer || c.settledBy != null || !s.covers(c.day)) continue;
          await tx.execute('UPDATE transactions SET settled_by = ?, updated_at = ? WHERE id = ?',
              [id, DateTime.now().toUtc().toIso8601String(), c.id]);
        }
        created++;
      }
      if (last != card.autoPayAfter) {
        await tx.execute('UPDATE accounts SET auto_pay_after = ? WHERE id = ?', [last, card.id]);
      }
    }
  });
  return created;
}
