import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/accounts/accounts_page.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';

import 'feature_test_helpers.dart';

/// 통화별 자주 쓰는 계좌, 입력 칸 순서, 오래 안 쓴 자산 숨기기.
void main() {
  final today = LocalDay.today();
  LocalDay ago(int days) => LocalDay.fromDayNumber(today.dayNumber - days);
  const tall = Size(500, 1400);

  Future<String> account(FakeRepo repo, String name, CurrencyCode currency, {String opening = '0', bool hidden = false}) =>
      repo.saveAccount(name: name, kind: AccountKind.bank, currency: currency, openingBalance: Decimal.parse(opening), isHidden: hidden);

  Future<void> spend(FakeRepo repo, String id, int times, {int daysAgo = 1, TransactionKind kind = TransactionKind.expense}) async {
    for (var i = 0; i < times; i++) {
      await repo.saveTransaction(TxnDraft(day: ago(daysAgo), kind: kind, amount: Decimal.fromInt(10), accountId: id));
    }
  }

  Future<void> save(WidgetTester tester, FakeRepo repo, {String amount = '5'}) async {
    await tester.enterText(find.byKey(const Key('editor.amount')), amount);
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
  }

  Future<(FakeRepo, {String krw, String vnd, String salary})> ledger() async {
    final repo = FakeRepo();
    final krw = await account(repo, '생활비 통장', CurrencyCode.krw);
    await account(repo, '동 현금', CurrencyCode.vnd);
    final vnd = await account(repo, '동 통장', CurrencyCode.vnd);
    final salary = await account(repo, '월급 통장', CurrencyCode.krw);
    await spend(repo, krw, 5);
    await spend(repo, vnd, 3);
    await spend(repo, salary, 2, kind: TransactionKind.income);
    return (repo, krw: krw, vnd: vnd, salary: salary);
  }

  testWidgets('새 거래는 자주 쓰는 계좌로 시작하고, 통화를 바꾸면 그 통화에서 자주 쓰는 계좌가 된다', (tester) async {
    final (repo, :krw, :vnd, salary: _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    expect(find.text('생활비 통장 (KRW)'), findsOneWidget);
    expect(find.text('KRW'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor.currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VND').last);
    await tester.pumpAndSettle();
    expect(find.text('동 통장 (VND)'), findsOneWidget);
    await save(tester, repo);
    expect(repo.txns.last.accountId, vnd);
    expect(krw, isNot(vnd));
  });

  testWidgets('가족이 더 많이 쓴 계좌보다 내가 자주 쓰는 계좌를 먼저 고르고, 내 거래가 없으면 가족의 것을 따른다', (tester) async {
    final repo = FakeRepo();
    final family = await account(repo, '가족 카드', CurrencyCode.krw);
    final own = await account(repo, '내 카드', CurrencyCode.krw);
    repo.author = 'spouse';
    await spend(repo, family, 6);
    await pumpPage(tester, repo, const TransactionEditorPage(key: ValueKey(1)), size: tall);
    expect(find.text('가족 카드 (KRW)'), findsOneWidget);
    repo.author = 'me';
    await spend(repo, own, 2);
    await pumpPage(tester, repo, const TransactionEditorPage(key: ValueKey(2)), size: tall);
    expect(find.text('내 카드 (KRW)'), findsOneWidget);
  });

  testWidgets('금액을 넣는 동안 키보드 위에 쓰는 통화가 나오고, 누르면 통화와 계좌가 바뀐다', (tester) async {
    final (repo, krw: _, :vnd, salary: _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    const bar = Key('editor.currencyBar');
    expect(find.byKey(bar), findsNothing, reason: '키보드가 없으면 나오지 않는다');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byKey(bar), findsOneWidget);
    expect(tester.getBottomLeft(find.byKey(bar)).dy, tall.height - 300);
    expect(find.text('₩ KRW'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('editor.amount')), '50000');
    await tester.tap(find.text('₫ VND'));
    await tester.pumpAndSettle();
    expect(find.text('동 통장 (VND)'), findsOneWidget);
    expect(find.byKey(bar), findsOneWidget, reason: '키보드가 닫히지 않는다');
    expect(find.text('50,000'), findsOneWidget, reason: '넣은 금액은 그대로');

    await tester.showKeyboard(find.byKey(const Key('editor.content')));
    await tester.pumpAndSettle();
    expect(find.byKey(bar), findsNothing, reason: '금액 칸을 떠나면 사라진다');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.txns.last.accountId, vnd);
  });

  testWidgets('입력줄에서 온 통화에 맞는 자주 쓰는 계좌를 고른다', (tester) async {
    final (repo, krw: _, :vnd, salary: _) = await ledger();
    await pumpPage(tester, repo, TransactionEditorPage(prefill: TransactionPrefill(currency: CurrencyCode.vnd)), size: tall);
    await save(tester, repo);
    expect(repo.txns.last.accountId, vnd);
  });

  testWidgets('수입으로 바꾸면 수입에 자주 쓰는 계좌, 직접 고른 계좌는 그대로', (tester) async {
    final (repo, krw: _, vnd: _, :salary) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await tester.tap(find.text('수입'));
    await tester.pumpAndSettle();
    expect(find.text('월급 통장 (KRW)'), findsOneWidget);

    await tester.tap(find.text('월급 통장 (KRW)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동 현금 (VND)').last);
    await tester.pumpAndSettle();
    expect(find.text('VND'), findsOneWidget, reason: '계좌를 고르면 금액 칸의 통화가 따라간다');
    await tester.tap(find.text('지출'));
    await tester.pumpAndSettle();
    expect(find.text('동 현금 (VND)'), findsOneWidget);
    expect(salary, isNotEmpty);
  });

  testWidgets('최근 90일을 먼저 보고, 숨긴 계좌는 고르지 않는다', (tester) async {
    final repo = FakeRepo();
    final old = await account(repo, '옛 카드', CurrencyCode.krw);
    final hidden = await account(repo, '숨긴 통장', CurrencyCode.krw, hidden: true);
    final now = await account(repo, '새 카드', CurrencyCode.krw);
    await spend(repo, old, 9, daysAgo: 200);
    await spend(repo, hidden, 5);
    await spend(repo, now, 1);
    await pumpPage(tester, repo, const TransactionEditorPage(), size: tall);
    await save(tester, repo);
    expect(repo.txns.last.accountId, now);
  });

  testWidgets('위에서부터 날짜·자산·금액·분류·내용 순서다', (tester) async {
    await pumpPage(tester, FakeRepo(), const TransactionEditorPage(), size: tall);
    // 테스트 화면의 언어는 영어로 잡혀서 한국어에서만 '자산'인 칸이 '계좌'로 나온다.
    final tops = [for (final label in ['날짜', '계좌', '금액', '분류', '내용', '메모', '환급 예정']) tester.getTopLeft(find.text(label).first).dy];
    expect(tops, [...tops]..sort());
    // 이름은 왼쪽 한 줄, 값 칸은 모두 같은 자리에서 시작한다.
    final lefts = {for (final label in ['날짜', '계좌', '금액', '분류', '내용', '메모', '태그']) tester.getTopLeft(find.text(label).first).dx};
    expect(lefts, hasLength(1));
    final fields = {for (final key in ['editor.date', 'editor.amount', 'editor.content']) tester.getTopLeft(find.byKey(Key(key))).dx};
    expect(fields, hasLength(1));
    expect(find.text(DateFormat.yMMMEd('en_US').format(today.startDate)), findsOneWidget);
  });

  testWidgets('오래 안 쓴 자산을 골라 숨기고, 거래와 총자산은 그대로다', (tester) async {
    final repo = FakeRepo();
    await account(repo, '빈 통장', CurrencyCode.krw);
    final savings = await account(repo, '적금', CurrencyCode.krw, opening: '1000');
    final old = await account(repo, '옛 통장', CurrencyCode.krw, opening: '10');
    await spend(repo, old, 1, daysAgo: 120);
    await spend(repo, repo.accounts.first.id, 1);
    await pumpPage(tester, repo, const AccountsPage(), size: tall);
    expect(find.text('오래 안 쓴 자산 3개'), findsOneWidget);
    expect(find.text('₩1,000'), findsWidgets);

    await tester.tap(find.byKey(const Key('accounts.unused')));
    await tester.pumpAndSettle();
    CheckboxListTile box(String id) => tester.widget(find.byKey(ValueKey('unused.$id')));
    expect(box(savings).value, isFalse, reason: '잔액이 있으면 미리 고르지 않는다');
    expect(box(old).value, isTrue);
    await tester.tap(find.byKey(const Key('unused.hide')));
    await tester.pumpAndSettle();

    expect({for (final a in repo.accounts) if (a.isHidden) a.name}, {'빈 통장', '옛 통장'});
    expect(repo.txns.length, 2);
    expect(find.text('숨긴 자산 2개'), findsOneWidget);
    expect(find.text('옛 통장'), findsNothing);
    // 1,000 + 10 − 10 − 10
    expect(tester.widget<Widget>(find.byKey(const Key('accounts.netWorth'))), isNotNull);
    expect(find.descendant(of: find.byKey(const Key('accounts.netWorth')), matching: find.text('₩990')), findsOneWidget);
  });

  testWidgets('쓴 지 90일이 안 된 가계부에는 권하지 않는다', (tester) async {
    final repo = FakeRepo();
    await account(repo, '빈 통장', CurrencyCode.krw);
    await spend(repo, repo.accounts.first.id, 1);
    await pumpPage(tester, repo, const AccountsPage(), size: tall);
    expect(find.byKey(const Key('accounts.unused')), findsNothing);
  });
}
