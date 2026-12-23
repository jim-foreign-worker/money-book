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

  testWidgets('카드 설정: 결제일·마감일을 고르면 예시를 보여 주고, 자동 기록이 켜진 채 저장한다', (tester) async {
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
    expect(autoPay().value, isTrue, reason: '결제일 자동 기록은 기본으로 켜진다');

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    final saved = repo.accounts.firstWhere((a) => a.id == cardId);
    expect(saved.payDay, 14);
    expect(saved.closeDay, 31);
    expect(saved.autoPayAfter, repo.today.dayNumber);
    expect(saved.paymentAccountId, bank);
  });

  testWidgets('금액만 미리 갚으면 결제 예정액에서 빠진다', (tester) async {
    final (repo, bank, card) = await setUp(bankBalance: '500000', spent: '130000');
    await repo.saveTransaction(TxnDraft(
        day: today, kind: TransactionKind.transfer, amount: Decimal.parse('30000'), accountId: bank, counterAccountId: card));
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(600, 1400));
    expect(find.textContaining('결제 ₩100,000'), findsOneWidget);
  });

  group('체크카드', () {
    late FakeRepo repo;
    late String bank, check;
    final won = CurrencyCode.krw;

    Future<void> setUpCheck({bool linked = true}) async {
      repo = FakeRepo();
      bank = await repo.saveAccount(name: '국민은행', kind: AccountKind.bank, currency: won, openingBalance: Decimal.parse('100000'));
      check = await repo.saveAccount(name: '국민체크', kind: AccountKind.checkCard, currency: won, openingBalance: Decimal.zero);
      if (linked) await repo.setPaymentAccount(check, bank);
      await repo.saveTransaction(TxnDraft(day: today, kind: TransactionKind.expense, amount: Decimal.parse('12000'), accountId: check));
    }

    testWidgets('쓴 돈이 연결된 은행 잔액에서 바로 빠진다', (tester) async {
      await setUpCheck();
      await pumpPage(tester, repo, const AccountsPage(), size: const Size(600, 1400));
      expect(find.textContaining('국민은행에서 바로 빠짐'), findsOneWidget);
      expect(find.text('₩88,000'), findsWidgets);
      expect(find.textContaining('12,000'), findsNothing, reason: '카드에 마이너스 잔액이 쌓이지 않는다');
    });

    testWidgets('연결하지 않은 체크카드는 정하라고 알리고, 연결해야 저장된다', (tester) async {
      await setUpCheck(linked: false);
      final usd = await repo.saveAccount(name: '달러', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: Decimal.zero);
      expect(usd, isNotEmpty);
      await pumpPage(tester, repo, const AccountsPage(), size: const Size(600, 2000));
      expect(find.textContaining('연결 계좌를 정하세요'), findsOneWidget);

      await tester.tap(find.text('국민체크'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('accountEditor.linkNeeded')), findsOneWidget);
      expect(find.byKey(const Key('accountEditor.opening')), findsNothing);
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '저장')).onPressed, isNull);

      await tester.tap(find.text('정하지 않음'));
      await tester.pumpAndSettle();
      expect(find.text('달러 · USD'), findsNothing, reason: '거래가 있는 카드는 통화가 같은 계좌만');
      await tester.tap(find.text('국민은행 · KRW').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(repo.accounts.firstWhere((a) => a.id == check).paymentAccountId, bank);
      expect(find.textContaining('국민은행에서 바로 빠짐'), findsOneWidget);
    });
  });
}
