import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/ledger/card_billing.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/accounts/accounts_page.dart';

import 'feature_test_helpers.dart';

/// 카드 결제일: 결제 예정액, 결제 계좌 잔액 부족 경고, 카드 설정.
void main() {
  // 결제일이 사흘 뒤가 되게 정한다(잔액 부족은 7일 안의 결제만 본다).
  final today = LocalDay.today();
  final payDay = today.addingDays(3).day;
  final billing = CardBilling(payDay: payDay, closeDay: payDay == 1 ? 31 : payDay - 1);
  final statement = billing.nextStatement(today);

  Future<(FakeRepo, String bank, String card)> setUp({required String bankBalance, required String spent}) async {
    final repo = FakeRepo();
    final bank = await repo.saveAccount(name: '국민은행', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.parse(bankBalance));
    final card = await repo.saveAccount(name: '신한카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
    await repo.setPaymentAccount(card, bank);
    await repo.setCardBilling(card, payDay: billing.payDay, closeDay: billing.closeDay, autoPay: false);
    await repo.saveTransaction(TxnDraft(day: statement.from, kind: TransactionKind.expense, amount: Decimal.parse(spent), accountId: card));
    return (repo, bank, card);
  }

  testWidgets('카드 줄에 결제일과 예정액을, 결제 계좌가 모자라면 맨 위에 경고를 보여 준다', (tester) async {
    final (repo, _, card) = await setUp(bankBalance: '100000', spent: '130000');
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(600, 1400));
    expect(find.textContaining('결제 ₩130,000'), findsOneWidget);
    expect(find.byKey(ValueKey('accounts.shortfall.$card')), findsOneWidget);
    expect(find.text('신한카드 결제 계좌 잔액 부족'), findsOneWidget);
    expect(find.textContaining('₩30,000 모자랍니다'), findsOneWidget);
  });

  testWidgets('잔액이 넉넉하면 경고가 없다', (tester) async {
    final (repo, _, card) = await setUp(bankBalance: '500000', spent: '130000');
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(600, 1400));
    expect(find.textContaining('결제 ₩130,000'), findsOneWidget);
    expect(find.byKey(ValueKey('accounts.shortfall.$card')), findsNothing);
  });

  testWidgets('카드 설정: 결제일·마감일을 고르면 예시를 보여 주고, 자동 기록을 켜서 저장한다', (tester) async {
    final repo = FakeRepo();
    final bank = await repo.saveAccount(name: '국민은행', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
    final cardId = await repo.saveAccount(name: '신한카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
    await repo.setPaymentAccount(cardId, bank);
    final card = repo.accounts.firstWhere((a) => a.id == cardId);
    await pumpPage(tester, repo, AccountEditorPage(account: card, defaultCurrency: CurrencyCode.krw, hasTransactions: false),
        size: const Size(600, 2000));

    SwitchListTile autoPay() => tester.widget<SwitchListTile>(find.byKey(const Key('accountEditor.autoPay')));
    expect(autoPay().onChanged, isNull, reason: '결제일을 정하기 전에는 켤 수 없다');

    Future<void> pick(String key, String label) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await pick('accountEditor.payDay', '14일');
    await pick('accountEditor.closeDay', '말일');
    final example = tester.widget<Text>(find.byKey(const Key('accountEditor.billingExample'))).data!;
    expect(example, contains('사용분을'));
    expect(autoPay().onChanged, isNotNull);

    await tester.tap(find.byKey(const Key('accountEditor.autoPay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    final saved = repo.accounts.firstWhere((a) => a.id == cardId);
    expect(saved.payDay, 14);
    expect(saved.closeDay, 31);
    expect(saved.autoPayAfter, repo.today.dayNumber);
    expect(saved.paymentAccountId, bank);
  });
}
