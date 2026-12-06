import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/accounts/accounts_page.dart';
import 'package:money_book/features/accounts/balance_adjust.dart';

import 'feature_test_helpers.dart';

void main() {
  testWidgets('종류별 묶음·총자산·부채·개인 계좌', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('-30000'));
    await repo.saveAccount(name: '비상금', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('100000'), isPrivate: true);
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.income, amount: d('5000'), accountId: cash.id));

    await pumpPage(tester, repo, const AccountsPage());
    expect(find.text('카드'), findsOneWidget);
    expect(find.text('비상금'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.text('부채'), findsWidgets);
    // 5,000 + 100,000 − 30,000
    expect(find.text('₩75,000'), findsOneWidget);
  });

  testWidgets('숨긴 계좌는 메뉴로 감출 수 있다', (tester) async {
    final repo = FakeRepo();
    await repo.saveAccount(name: '옛 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'), isHidden: true);
    await pumpPage(tester, repo, const AccountsPage());
    expect(find.text('옛 통장'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '숨긴 계좌 보기'));
    await tester.pumpAndSettle();
    expect(find.text('옛 통장'), findsNothing);
  });

  testWidgets('계좌 추가', (tester) async {
    final repo = FakeRepo();
    await pumpPage(tester, repo, const AccountsPage());

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('accountEditor.name')), '월급통장');
    await tester.enterText(find.byKey(const Key('accountEditor.opening')), '1,000');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(repo.accounts.firstWhere((a) => a.name == '월급통장').openingBalance, d('1000'));
    expect(find.text('월급통장'), findsOneWidget);
  });

  testWidgets('거래 없는 계좌는 삭제, 거래가 있으면 안내만', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    final spare = await repo.saveAccount(name: '빈 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: d('100'), accountId: cash.id));
    await pumpPage(tester, repo, const AccountsPage());

    await tester.tap(find.text('현금').last);
    await tester.pumpAndSettle();
    expect(find.text('계좌 삭제'), findsNothing);
    expect(find.text('거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.text('빈 통장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('계좌 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(repo.accounts.any((a) => a.id == spare), isFalse);
  });

  testWidgets('순서 편집', (tester) async {
    final repo = FakeRepo();
    await repo.saveAccount(name: '둘째', kind: AccountKind.cash, currency: CurrencyCode.krw, openingBalance: d('0'));
    await pumpPage(tester, repo, const AccountsPage());
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '순서 편집'));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
  });

  testWidgets('잔액 수정: 기록 없이 시작 잔액만 맞추기', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await pumpPage(tester, repo, BalanceAdjustPage(account: cash, currentBalance: d('0')));

    await tester.enterText(find.byKey(const Key('balanceAdjust.target')), '12,000');
    await tester.pump();
    expect(find.text('지출·수입으로 기록할 때'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('잔액이 ₩12,000 늘어납니다'), findsOneWidget);
    await tester.tap(find.text('기록 없이 잔액만 맞추기'));
    await tester.pumpAndSettle();

    expect(repo.accounts.single.openingBalance, d('12000'));
    expect(repo.txns, isEmpty);
  });

  testWidgets('잔액 수정: 지출로 기록(기본 분류 기타)', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await pumpPage(tester, repo, BalanceAdjustPage(account: cash, currentBalance: d('10000')));

    await tester.enterText(find.byKey(const Key('balanceAdjust.target')), '7500');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('지출로 기록'));
    await tester.pumpAndSettle();

    final t = repo.txns.single;
    expect(t.kind, TransactionKind.expense);
    expect(t.amount, d('2500'));
    final etc = repo.categories.firstWhere((c) => c.kind == TransactionKind.expense && c.name == '기타');
    expect(t.categoryId, etc.id);
    expect(t.content, '잔액 수정');
  });
}
