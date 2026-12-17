import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/ledger_snapshot.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/data/schema.dart';
import 'package:money_book/features/settings/budget_page.dart';
import 'package:money_book/features/settings/categories_page.dart';
import 'package:money_book/features/settings/message_automation_help_page.dart';
import 'package:money_book/features/settings/pending_cancellations_page.dart';
import 'package:money_book/features/settings/recurring_page.dart';
import 'package:money_book/features/settings/settings_common.dart';
import 'package:money_book/features/transactions/refund_pending_page.dart';
import 'package:powersync/powersync.dart';
// ignore: deprecated_member_use
import 'package:powersync/sqlite3_common.dart' show ResultSet;

Household _household() => Household(ResultSet(['id', 'name', 'base_currency'], null, [
      ['h1', '내 가계부', 'KRW'],
    ]).first);

Category _category(String id, String name, {String? parent, String kind = 'expense', int order = 0}) =>
    Category(ResultSet(['id', 'parent_id', 'name', 'kind', 'sort_order'], null, [
      [id, parent, name, kind, order],
    ]).first);

Widget _app(Widget child, List overrides) => ProviderScope(
      overrides: [...overrides],
      child: MaterialApp(home: child),
    );

void main() {
  group('화면', () {
    testWidgets('분류 관리: 소분류와 건수, 수입 전환', (tester) async {
      await tester.pumpWidget(_app(const CategoriesPage(), [
        categoriesProvider.overrideWith((ref) => Stream.value([
              _category('food', '식비'),
              _category('eatout', '외식', parent: 'food'),
              _category('salary', '월급', kind: 'income'),
            ])),
        categoryUsageProvider.overrideWith((ref) => Stream.value({'food': 2, 'eatout': 3})),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('식비'), findsOneWidget);
      expect(find.text('외식'), findsOneWidget);
      expect(find.text('5건'), findsOneWidget);
      expect(find.text('3건'), findsOneWidget);
      expect(find.text('월급'), findsNothing);
      await tester.tap(find.text('수입'));
      await tester.pumpAndSettle();
      expect(find.text('월급'), findsOneWidget);
    });

    testWidgets('고정 지출 편집: 거래 템플릿으로 미리 채우기', (tester) async {
      final account = Account(ResultSet(['id', 'name', 'kind', 'currency', 'opening_balance', 'is_hidden', 'sort_order'], null, [
        ['a1', '카드', 'creditCard', 'KRW', '0', 0, 0],
      ]).first);
      final txn = Txn(ResultSet(['id', 'account_id', 'category_id', 'day_number', 'kind', 'amount', 'content', 'memo'], null, [
        ['t1', 'a1', 'food', LocalDay.of(2026, 3, 30)!.dayNumber, 'expense', '55000', '실손보험료', '메모'],
      ]).first);
      await tester.pumpWidget(_app(RecurringRuleEditorPage(template: txn), [
        snapshotProvider.overrideWithValue(AsyncValue.data(LedgerSnapshot(
            household: _household(), accounts: [account], categories: [_category('food', '식비')], rates: const []))),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('실손보험료'), findsOneWidget);
      expect(find.text('55,000'), findsOneWidget);
      expect(find.text('30일'), findsOneWidget);
      expect(find.text('카드 (KRW)'), findsOneWidget);
      expect(find.text('식비'), findsOneWidget);
      expect(find.text('그 달에 %lld일이 없으면 마지막 날에 기록합니다.'.replaceAll('%lld', '30')), findsOneWidget);
    });

    testWidgets('확인할 승인 취소: 비어 있음', (tester) async {
      await tester.pumpWidget(_app(const PendingCancellationsPage(), [
        pendingCancellationsProvider.overrideWith((ref) => Stream.value(<Txn>[])),
        snapshotProvider.overrideWithValue(AsyncValue.data(LedgerSnapshot(
            household: _household(), accounts: const [], categories: const [], rates: const []))),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('확인할 승인 취소가 없습니다'), findsOneWidget);
    });

    testWidgets('환급 예정: 오래된 것부터, 통화별 합계와 두 버튼', (tester) async {
      final accounts = [
        for (final (id, name, cur) in [('a1', '교통카드', 'KRW'), ('a2', 'USD 카드', 'USD')])
          Account(ResultSet(['id', 'name', 'kind', 'currency', 'opening_balance', 'is_hidden', 'sort_order'], null, [
            [id, name, 'creditCard', cur, '0', 0, 0],
          ]).first),
      ];
      Txn txn(String id, String account, int day, String amount, String content) =>
          Txn(ResultSet(['id', 'account_id', 'day_number', 'kind', 'amount', 'content', 'refund_pending'], null, [
            [id, account, LocalDay.of(2026, 12, day)!.dayNumber, 'expense', amount, content, 1],
          ]).first);
      final items = [txn('t1', 'a1', 1, '1400', '버스'), txn('t2', 'a1', 3, '1500', '택시'), txn('t3', 'a2', 4, '12', '호텔')];
      expect(items.every((t) => t.refundPending), isTrue);
      await tester.pumpWidget(_app(const RefundPendingPage(), [
        refundPendingProvider.overrideWith((ref) => Stream.value(items)),
        snapshotProvider.overrideWithValue(AsyncValue.data(LedgerSnapshot(
            household: _household(), accounts: accounts, categories: const [], rates: const []))),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('버스'), findsOneWidget);
      expect(find.text('택시'), findsOneWidget);
      expect(find.textContaining('₩2,900'), findsOneWidget);
      expect(find.textContaining(r'$12'), findsWidgets);
      expect(find.text('환급됨 (지출 지우기)'), findsNWidgets(3));
      expect(find.text('환급 예정 해제'), findsNWidgets(3));
    });

    testWidgets('환급 예정: 비어 있음', (tester) async {
      await tester.pumpWidget(_app(const RefundPendingPage(), [
        refundPendingProvider.overrideWith((ref) => Stream.value(<Txn>[])),
        snapshotProvider.overrideWithValue(AsyncValue.data(LedgerSnapshot(
            household: _household(), accounts: const [], categories: const [], rates: const []))),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('환급 예정인 지출이 없습니다'), findsOneWidget);
    });

    testWidgets('문자 자동 입력 안내: iOS 는 단축어, Android 는 나중에 지원', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.pumpWidget(_app(const MessageAutomationHelpPage(), []));
      expect(find.text('설정 방법 (iPhone)'), findsOneWidget);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(_app(const MessageAutomationHelpPage(key: ValueKey('a')), []));
      expect(find.text('설정 방법 (iPhone)'), findsNothing);
      expect(find.text('이 기기에서 카드 문자를 자동으로 받아 기록하는 기능은 나중에 지원할 예정입니다.'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test('거래로 만든 반복: 기록일이 거래일보다 뒤면 그달 회차를 기준으로 한다', () {
    final start = LocalDay.of(2026, 12, 5)!;
    final later = templateOccurrence(dayOfMonth: 25, start: start, templateDay: start);
    expect(later.occurrence, LocalDay.of(2026, 12, 25));
    expect(later.last, LocalDay.of(2026, 12, 25));
    final earlier = templateOccurrence(dayOfMonth: 1, start: start, templateDay: start);
    expect(earlier.occurrence, LocalDay.of(2026, 12, 1));
    expect(earlier.last, start);
  });

  group('저장소', () {
    late Directory dir;
    late PowerSyncDatabase db;
    late LedgerRepository repo;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mb_settings');
      db = PowerSyncDatabase(schema: schema, path: '${dir.path}/test.db');
      await db.initialize();
      repo = LedgerRepository(db, await LedgerRepository.ensureDefaults(db, baseCurrency: CurrencyCode.krw));
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    test('거래에서 만든 고정 지출은 다음 달부터 만든다', () async {
      final account = (await repo.watchAccounts().first).first;
      final day = LocalDay.today();
      final txnId = await repo.saveTransaction(
          TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.fromInt(9900), accountId: account.id, content: '통신비'));
      final ruleId = await repo.saveRecurringRule(
          content: '통신비', kind: TransactionKind.expense, amount: Decimal.fromInt(9900), dayOfMonth: day.day, start: day, accountId: account.id);
      await repo.setRecurringLastGenerated(ruleId, day.dayNumber);
      await repo.setTransactionRecurringKey(txnId, '$ruleId:${day.dayNumber}');
      expect(await generateDueRecurring(repo), 0);
      final all = await repo.watchAllTransactions().first;
      expect(all.length, 1);
      expect(all.single.recurringKey, '$ruleId:${day.dayNumber}');
    });

    test('5일 거래로 매월 25일 반복을 만들어도 그달에 한 번 더 만들지 않는다', () async {
      final account = (await repo.watchAccounts().first).first;
      final day = LocalDay.of(2026, 12, 5)!;
      final txnId = await repo.saveTransaction(
          TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.fromInt(9900), accountId: account.id, content: '통신비'));
      final ruleId = await repo.saveRecurringRule(
          content: '통신비', kind: TransactionKind.expense, amount: Decimal.fromInt(9900), dayOfMonth: 25, start: day, accountId: account.id);
      final (:occurrence, :last) = templateOccurrence(dayOfMonth: 25, start: day, templateDay: day);
      await repo.setRecurringLastGenerated(ruleId, last.dayNumber);
      await repo.setTransactionRecurringKey(txnId, '$ruleId:${occurrence.dayNumber}');
      expect(await generateDueRecurring(repo, today: LocalDay.of(2026, 12, 28)), 0);
      expect(await generateDueRecurring(repo, today: LocalDay.of(2027, 1, 26)), 1);
      final all = await repo.watchAllTransactions().first;
      expect(all.map((t) => t.day).toSet(), {day, LocalDay.of(2027, 1, 25)});
    });

    test('예산 사용액: 대분류별 합계, 소분류는 부모로', () async {
      final account = (await repo.watchAccounts().first).first;
      final food = (await repo.watchCategories().first).firstWhere((c) => c.name == '식비');
      final eatout = await repo.saveCategory(name: '외식', kind: TransactionKind.expense, parentId: food.id);
      final day = LocalDay.today();
      for (final (amount, cat) in [(1000, food.id), (2500, eatout), (700, null)]) {
        await repo.saveTransaction(TxnDraft(
            day: day, kind: TransactionKind.expense, amount: Decimal.fromInt(amount), accountId: account.id, categoryId: cat));
      }
      await repo.saveTransaction(
          TxnDraft(day: day, kind: TransactionKind.income, amount: Decimal.fromInt(99999), accountId: account.id));
      await repo.db.execute("INSERT INTO budgets (id, household_id, category_id, year_month_key, amount, updated_at) VALUES ('x', ?, NULL, 0, '5', '')",
          [repo.householdId]);
      await repo.deleteLegacyTotalBudgets();
      expect(await repo.budgets(), isEmpty);

      final snap = LedgerSnapshot(
        household: await repo.watchHousehold().first,
        accounts: await repo.watchAccounts().first,
        categories: await repo.watchCategories().first,
        rates: const [],
      );
      final usage = BudgetUsage.of(snap, await repo.transactionsBetween(day.dayNumber, day.dayNumber));
      expect(usage.total, Decimal.fromInt(4200));
      expect(usage.byTopCategory[food.id], Decimal.fromInt(3500));
      expect(usage.missingRateCount, 0);
    });
  });
}
