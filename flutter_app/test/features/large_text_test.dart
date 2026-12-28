import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/home_shell.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/ledger/budget_check.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/statistics/statistics_page.dart';
import 'package:money_book/features/transactions/ledger_tabs.dart';
import 'package:money_book/features/transactions/transactions_page.dart';
import 'package:money_book/ui/components.dart';

import 'feature_test_helpers.dart';

/// 큰 글씨(접근성 크기)와 되돌리기 안내의 배치.
/// 시험용 글꼴은 글자마다 정사각형이라 실제보다 두 배쯤 넓다: 여기서 1.7배면 실제로는 가장 큰 접근성 글씨쯤 된다.
void main() {
  Future<FakeRepo> ledger() async {
    final repo = FakeRepo();
    for (final (kind, amount) in [(TransactionKind.income, '123456789'), (TransactionKind.expense, '98765432')]) {
      await repo.saveTransaction(TxnDraft(
        kind: kind,
        day: LocalDay.today(),
        amount: d(amount),
        accountId: repo.accounts.first.id,
        categoryId: repo.categories.firstWhere((c) => c.kind == kind).id,
      ));
    }
    return repo;
  }

  void largeText(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// 화면에 보이는 금액끼리 겹치거나 맞닿지 않는지.
  void expectAmountsApart(WidgetTester tester, Finder within) {
    final found = find.descendant(of: within, matching: find.byType(AmountText));
    final rects = [for (final e in found.evaluate()) tester.getRect(find.byWidget(e.widget))];
    expect(rects.length, greaterThan(1));
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].deflate(0.5).overlaps(rects[j].deflate(0.5)), isFalse, reason: '${rects[i]} ${rects[j]}');
      }
    }
  }

  for (final scale in [1.0, 1.7, 3.0]) {
    testWidgets('글자 $scale배: 일일·월별 보기가 넘치지 않고 요약 숫자가 붙지 않는다', (tester) async {
      largeText(tester, scale);
      for (final tab in [LedgerTab.daily, LedgerTab.monthly]) {
        await pumpPage(tester, await ledger(), TransactionsPage(tabs: [tab]), size: const Size(375, 800));
        expect(tester.takeException(), isNull);
        expectAmountsApart(tester, find.byType(SummaryCells));
        final cells = [
          for (final e in find.descendant(of: find.byType(SummaryCells), matching: find.byType(AmountText)).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ];
        expect(cells[1].left - cells[0].right, greaterThanOrEqualTo(11));
      }
    });

    testWidgets('글자 $scale배: 통계 화면의 달·연도 단추가 화면 안에 있다', (tester) async {
      largeText(tester, scale);
      await pumpPage(tester, await ledger(), const StatisticsPage(), size: const Size(375, 800));
      expect(tester.getRect(find.byIcon(Icons.chevron_right).first).right, lessThanOrEqualTo(375));
      expect(tester.getRect(find.byIcon(Icons.chevron_left).first).left, greaterThan(0));
    });

    testWidgets('글자 $scale배: 예산 줄이 넘치지 않는다', (tester) async {
      largeText(tester, scale);
      await pumpPage(
        tester,
        FakeRepo(),
        Scaffold(
          body: ListView(children: [
            BudgetProgressRow(
                title: '식비', check: BudgetCheck(budget: d('1234567'), spent: d('7654321')), currency: CurrencyCode.krw),
          ]),
        ),
        size: const Size(375, 800),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('글자 $scale배: 아래 탭 이름이 한 줄로 나온다', (tester) async {
      largeText(tester, scale);
      const labels = ['거래거래거래', '통계', '자산', '설정'];
      await pumpPage(
        tester,
        FakeRepo(),
        Scaffold(
          bottomNavigationBar: FittedTabLabels(
            labels: labels,
            child: NavigationBar(destinations: [
              for (final l in labels) NavigationDestination(icon: const Icon(Icons.circle), label: l),
            ]),
          ),
        ),
        size: const Size(360, 700),
      );
      final heights = {for (final l in labels) tester.getSize(find.text(l)).height.round()};
      expect(heights, hasLength(1));
      expect(heights.single, lessThan(26), reason: '두 줄이면 더 높다');
    });
  }

  testWidgets('되돌리기 안내가 빠른 입력줄을 가리지 않는다', (tester) async {
    await pumpPage(tester, await ledger(), const TransactionsPage(tabs: [LedgerTab.daily]), size: const Size(375, 800));
    await tester.drag(find.byType(Dismissible).first, const Offset(-400, 0));
    await tester.pumpAndSettle();
    final undo = tester.getRect(find.byType(SnackBarAction));
    final bar = tester.getRect(find.byIcon(Icons.playlist_add));
    expect(undo.bottom, lessThanOrEqualTo(bar.top));
    await tester.tap(find.byIcon(Icons.playlist_add)); // 가려져 있으면 눌리지 않는다
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsPage), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}
