import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/rates/exchange_rates_page.dart';
import 'package:money_book/features/statistics/statistics_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feature_test_helpers.dart';

void main() {
  final today = LocalDay.of(2026, 12, 6)!;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('통계: 분류별·환율 없는 거래·연간 전환', (tester) async {
    final repo = FakeRepo();
    {
      final cash = repo.accounts.single;
      final food = repo.categories.firstWhere((c) => c.name == '식비');
      final usd = await repo.saveAccount(name: 'USD', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: d('0'));
      await repo.saveTransaction(TxnDraft(day: today, kind: TransactionKind.expense, amount: d('30000'), accountId: cash.id, categoryId: food.id));
      await repo.saveTransaction(TxnDraft(day: today, kind: TransactionKind.income, amount: d('100000'), accountId: cash.id));
      await repo.saveTransaction(TxnDraft(day: today, kind: TransactionKind.expense, amount: d('5'), accountId: usd));
    }
    await pumpPage(tester, repo, StatisticsPage(today: today));

    expect(find.text('식비'), findsOneWidget);
    expect(find.text('₩30,000'), findsWidgets);
    expect(find.text('환율이 없어 빠진 거래'), findsOneWidget);
    expect(find.text('2026-12-06 · USD'), findsOneWidget);
    expect(find.byKey(const Key('statistics.donut')), findsOneWidget);

    await tester.tap(find.widgetWithText(SegmentedButton<TransactionKind>, '수입'));
    await tester.pump();
    expect(find.text('미분류'), findsOneWidget);

    await tester.tap(find.widgetWithText(SegmentedButton<StatsPeriod>, '연간'));
    await tester.pump();
    expect(find.text('저축률'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('월별'), 300);
    expect(find.text('월별'), findsOneWidget);
    expect(find.byKey(const Key('statistics.trend')), findsOneWidget);
  });

  testWidgets('통계: 넓은 화면은 두 열', (tester) async {
    final repo = FakeRepo();
    await pumpPage(tester, repo, StatisticsPage(today: today), size: const Size(1200, 800));
    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.text('이 기간 지출 내역이 없습니다.'), findsOneWidget);
  });

  testWidgets('환율: 환율 없음 → 직접 입력하면 오늘 환율로 보인다, 삭제', (tester) async {
    final repo = FakeRepo();
    await repo.saveAccount(name: 'VND', kind: AccountKind.bank, currency: CurrencyCode.vnd, openingBalance: d('0'));
    await pumpPage(tester, repo, const ExchangeRatesPage());
    expect(find.text('환율 없음'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rates.addManual')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('manualRate.rate')), '0.055');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(find.text('환율 없음'), findsNothing);
    // 0.055 → 1,000 VND = ₩55
    expect(find.text('1,000 VND'), findsOneWidget);
    expect(find.text('₩55'), findsOneWidget);
    expect(find.textContaining('직접 입력'), findsWidgets);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('환율 없음'), findsOneWidget);
  });

  test('표시 단위', () {
    expect(ExchangeRatesPage.displayUnit(d('1350')), 1);
    expect(ExchangeRatesPage.displayUnit(d('0.055')), 1000);
  });
}
