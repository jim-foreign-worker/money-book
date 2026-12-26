import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/money.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/transactions/billing_pending_page.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';

import 'feature_test_helpers.dart';

/// 해외 결제: 원화 카드로 외화를 결제하고, 청구 금액이 나오면 확정한다.
void main() {
  final today = LocalDay.today();
  final usd50 = Money(d('50'), CurrencyCode.usd);
  const tall = Size(500, 1600);

  Future<(FakeRepo, String card, String dollars)> ledger({bool rate = true}) async {
    final repo = FakeRepo();
    final card = await repo.saveAccount(name: '신용카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('0'));
    final dollars = await repo.saveAccount(name: '달러 통장', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: d('0'));
    if (rate) await repo.setManualRate(day: today, base: CurrencyCode.usd, quote: CurrencyCode.krw, rate: d('1385'));
    return (repo, card, dollars);
  }

  Future<void> choose(WidgetTester tester, Finder from, String to) async {
    await tester.tap(from);
    await tester.pumpAndSettle();
    await tester.tap(find.text(to).last);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String key, String text) async {
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
  }

  String billed(WidgetTester tester) => tester.widget<TextField>(find.byKey(const Key('editor.billed'))).controller!.text;
  bool pending(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(const Key('editor.billingPending'))).value;

  testWidgets('카드를 고르고 통화를 바꾸면 카드는 그대로, 환율로 계산한 예상 금액이 청구 전으로 저장된다', (tester) async {
    final (repo, card, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await choose(tester, find.text('현금 (KRW)'), '신용카드 (KRW)');
    expect(find.byKey(const Key('editor.billed')), findsNothing);
    await choose(tester, find.byKey(const Key('editor.currency')), 'USD');
    expect(find.text('신용카드 (KRW)'), findsOneWidget);
    await enter(tester, 'editor.amount', '50');
    expect(billed(tester), '69,250');
    expect(pending(tester), isTrue);
    await save(tester);
    final t = repo.txns.single;
    expect((t.accountId, t.amount, t.original, t.billingPending), (card, d('69250'), usd50, true));
  });

  testWidgets('직접 고르지 않았으면 그 통화의 계좌로 바뀌고 해외 결제가 아니다', (tester) async {
    final (repo, _, dollars) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await choose(tester, find.byKey(const Key('editor.currency')), 'USD');
    expect(find.byKey(const Key('editor.billed')), findsNothing);
    await enter(tester, 'editor.amount', '50');
    await save(tester);
    expect((repo.txns.single.accountId, repo.txns.single.original), (dollars, null));
  });

  testWidgets('통화를 먼저 고르고 카드를 고르면 해외 결제, 통장을 고르면 그 통장의 통화', (tester) async {
    final (repo, _, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await choose(tester, find.byKey(const Key('editor.currency')), 'USD');
    await choose(tester, find.text('달러 통장 (USD)'), '신용카드 (KRW)');
    expect(find.byKey(const Key('editor.billed')), findsOneWidget);
    await choose(tester, find.text('신용카드 (KRW)'), '현금 (KRW)');
    expect(find.byKey(const Key('editor.billed')), findsNothing);
  });

  testWidgets('가진 계좌에 없는 통화도 고를 수 있고, 환율이 없으면 청구 금액을 직접 넣는다', (tester) async {
    final (repo, card, _) = await ledger(rate: false);
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await choose(tester, find.text('현금 (KRW)'), '신용카드 (KRW)');
    await choose(tester, find.byKey(const Key('editor.currency')), '다른 통화');
    await tester.tap(find.textContaining('EUR').last);
    await tester.pumpAndSettle();
    await enter(tester, 'editor.amount', '20');
    expect(billed(tester), isEmpty);
    await save(tester);
    expect(repo.txns, isEmpty, reason: '청구 금액 없이는 저장하지 않는다');
    await enter(tester, 'editor.billed', '30100');
    expect(pending(tester), isFalse, reason: '직접 넣은 금액은 확정으로 본다');
    await save(tester);
    final t = repo.txns.single;
    expect((t.accountId, t.amount, t.original, t.billingPending), (card, d('30100'), Money(d('20'), CurrencyCode.eur), false));
  });

  testWidgets('저장한 거래를 열면 외화와 예상 금액이 그대로 있고, 청구 금액으로 고칠 수 있다', (tester) async {
    final (repo, card, _) = await ledger();
    await repo.saveTransaction(TxnDraft(
        day: today, kind: TransactionKind.expense, amount: d('68000'), accountId: card, original: usd50, billingPending: true));
    await pumpPage(tester, repo, TransactionEditorPage(item: repo.txns.single), size: tall);
    expect(tester.widget<TextField>(find.byKey(const Key('editor.amount'))).controller!.text, '50');
    expect(billed(tester), '68,000', reason: '열기만 해서는 다시 계산하지 않는다');
    await enter(tester, 'editor.billed', '70430');
    await save(tester);
    expect((repo.txns.single.amount, repo.txns.single.original, repo.txns.single.billingPending), (d('70430'), usd50, false));
  });

  testWidgets('청구 전 목록에서 청구 금액을 넣으면 확정되어 빠진다', (tester) async {
    final (repo, card, _) = await ledger();
    await repo.saveTransaction(TxnDraft(
        day: today, kind: TransactionKind.expense, amount: d('69250'), accountId: card, content: '책', original: usd50, billingPending: true));
    final id = repo.txns.single.id;
    await pumpPage(tester, repo, const BillingPendingPage());
    expect(find.text('책'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('billing.confirm.$id')));
    await tester.pumpAndSettle();
    await enter(tester, 'billing.amount', '70430');
    await tester.tap(find.byKey(const Key('billing.save')));
    await tester.pumpAndSettle();
    expect(find.text('청구 전인 해외 결제가 없습니다'), findsOneWidget);
    expect((repo.txns.single.amount, repo.txns.single.original), (d('70430'), usd50));
  });

  Future<void> openConfirmed(WidgetTester tester, FakeRepo repo, String card) async {
    await repo.saveTransaction(
        TxnDraft(day: today, kind: TransactionKind.expense, amount: d('70430'), accountId: card, original: usd50));
    await pumpPage(tester, repo, TransactionEditorPage(item: repo.txns.single), size: tall);
  }

  String amount(WidgetTester tester) => tester.widget<TextField>(find.byKey(const Key('editor.amount'))).controller!.text;

  testWidgets('해외 결제의 계좌를 원화 통장으로 바꾸면 외화 숫자가 아니라 청구 금액으로 저장된다', (tester) async {
    final (repo, card, _) = await ledger();
    await openConfirmed(tester, repo, card);
    await choose(tester, find.text('신용카드 (KRW)'), '현금 (KRW)');
    expect(amount(tester), '70,430');
    await save(tester);
    expect((repo.txns.single.amount, repo.txns.single.original), (d('70430'), null));
  });

  testWidgets('계좌를 비웠다가 다시 골라도 청구 금액을 잃지 않는다', (tester) async {
    final (repo, card, _) = await ledger();
    await openConfirmed(tester, repo, card);
    await choose(tester, find.text('신용카드 (KRW)'), '선택');
    await choose(tester, find.text('선택').first, '현금 (KRW)');
    expect(amount(tester), '70,430');
  });

  testWidgets('그 외화 통장으로 바꾸면 외화 금액 그대로', (tester) async {
    final (repo, card, dollars) = await ledger();
    await openConfirmed(tester, repo, card);
    await choose(tester, find.text('신용카드 (KRW)'), '달러 통장 (USD)');
    await save(tester);
    expect((repo.txns.single.accountId, repo.txns.single.amount, repo.txns.single.original), (dollars, d('50'), null));
  });

  testWidgets('이체로 바꾸면 청구 금액이 되고, 지출로 되돌려도 외화로 보지 않는다', (tester) async {
    final (repo, card, _) = await ledger();
    await openConfirmed(tester, repo, card);
    await tester.tap(find.text('이체'));
    await tester.pumpAndSettle();
    expect(amount(tester), '70,430');
    await tester.tap(find.text('지출'));
    await tester.pumpAndSettle();
    expect(amount(tester), '70,430');
    expect(find.byKey(const Key('editor.billed')), findsNothing);
  });
}
