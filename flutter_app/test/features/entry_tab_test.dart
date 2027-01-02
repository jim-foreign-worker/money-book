import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/app_settings.dart';
import 'package:money_book/app/home_shell.dart';
import 'package:money_book/app/money_book_app.dart';
import 'package:money_book/app/theme_color.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/settings/theme_color_page.dart';
import 'package:money_book/features/transactions/category_grid.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feature_test_helpers.dart';

/// 휴대폰의 첫 화면('입력' 탭)과 테마 색.
void main() {
  const phone = Size(390, 844);
  final amount = find.byKey(const Key('editor.amount'));
  final save = find.byKey(const Key('editor.save'));
  setUp(() => SharedPreferences.setMockInitialValues({'lastRateSyncDay': 999999}));

  Finder category(FakeRepo repo, String name) =>
      find.byKey(ValueKey('category.${repo.categories.firstWhere((c) => c.name == name && c.kind == TransactionKind.expense).id}'));

  Future<void> tab(WidgetTester t, FakeRepo repo, {Size size = phone}) =>
      pumpPage(t, repo, const TransactionEditorPage.tab(), size: size);

  testWidgets('금액과 분류만 고르고 저장하면 비워지고 이어서 적는다', (tester) async {
    final repo = FakeRepo();
    await tab(tester, repo);
    expect(tester.testTextInput.isVisible, isFalse); // 열자마자 키보드가 화면을 가리지 않는다
    await tester.enterText(amount, '4000');
    await tester.ensureVisible(category(repo, '기타'));
    await tester.pumpAndSettle();
    await tester.tap(category(repo, '기타'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.txns.single.amount, d('4000'));
    expect(repo.txns.single.day, LocalDay.today());
    expect(repo.txns.single.categoryId, repo.categories.firstWhere((c) => c.name == '기타' && c.kind == TransactionKind.expense).id);
    expect(find.byType(TransactionEditorPage), findsOneWidget);
    expect(tester.widget<TextField>(amount).controller!.text, isEmpty);

    await tester.enterText(amount, '500');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.txns.length, 2);
    expect(repo.txns.map((t) => t.categoryId), contains(null)); // 앞 거래의 분류가 남지 않는다
  });

  testWidgets('금액을 넣고 분류를 고르면 키패드가 닫히고 금액은 남는다', (tester) async {
    final repo = FakeRepo();
    await tab(tester, repo);
    final done = find.byKey(const Key('editor.keypadDone'));
    expect(done, findsNothing);
    await tester.showKeyboard(amount);
    await tester.enterText(amount, '4000');
    await tester.pumpAndSettle();
    expect(done, findsOneWidget);
    await tester.ensureVisible(category(repo, '기타'));
    await tester.pumpAndSettle();
    await tester.tap(category(repo, '기타'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(done, findsNothing);
    expect(tester.widget<TextField>(amount).controller!.text, '4,000');
  });

  testWidgets('키패드 위의 완료를 누르면 금액은 남고 키패드만 닫힌다', (tester) async {
    await tab(tester, FakeRepo());
    await tester.showKeyboard(amount);
    await tester.enterText(amount, '4000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editor.keypadDone')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byKey(const Key('editor.currencyBar')), findsNothing);
    expect(tester.widget<TextField>(amount).controller!.text, '4,000');
  });

  testWidgets('수수료 칸의 키패드에도 완료가 있고, 통화는 금액 칸에서만 나온다', (tester) async {
    await tab(tester, FakeRepo());
    await tester.tap(find.text('이체'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byKey(const Key('editor.fee')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('editor.currencyBar.KRW')), findsNothing);
    await tester.tap(find.byKey(const Key('editor.keypadDone')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('거래 추가 창에서도 분류를 고르면 키패드가 닫힌다', (tester) async {
    await pumpPage(tester, FakeRepo(), const TransactionEditorPage(), size: phone);
    await tester.enterText(amount, '4000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editor.category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기타').last);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.widget<TextField>(amount).controller!.text, '4,000');
  });

  testWidgets('금액 없이 저장을 누르면 저장하지 않고 이유를 알린다', (tester) async {
    final repo = FakeRepo();
    await tab(tester, repo);
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('금액을 입력하세요.'), findsOneWidget);
    expect(repo.txns, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('앞뒤 단추로 날짜를 옮긴다', (tester) async {
    final repo = FakeRepo();
    await tab(tester, repo);
    await tester.tap(find.byTooltip('전날'));
    await tester.pumpAndSettle();
    await tester.enterText(amount, '10');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.txns.single.day.dayNumber, LocalDay.today().dayNumber - 1);
  });

  testWidgets('켜 둔 사이 고른 계좌를 숨기면 다른 계좌로 바꾼다', (tester) async {
    final repo = FakeRepo();
    await tab(tester, repo);
    final bank = await repo.saveAccount(name: '은행', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    final cash = repo.accounts.first;
    await repo.saveAccount(id: cash.id, name: cash.name, kind: cash.kind, currency: cash.currency, openingBalance: d('0'), isHidden: true);
    await tester.pumpAndSettle();
    await tester.enterText(amount, '10');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.txns.single.accountId, bank);
  });

  for (final (scale, width) in [(1.0, 320.0), (1.7, 375.0), (3.0, 375.0)]) {
    testWidgets('글자 $scale배, 너비 $width 에서 넘치지 않는다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tab(tester, FakeRepo(), size: Size(width, 800));
      await tester.showKeyboard(amount);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editor.keypadDone')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await pumpPage(tester, FakeRepo(), const ThemeColorPage(), size: Size(width, 800));
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> app(WidgetTester tester, FakeRepo repo) async {
    debugIsDesktop = false;
    addTearDown(() => debugIsDesktop = null);
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo), initialLanguageProvider.overrideWithValue(AppLanguage.ko)],
      child: const MoneyBookApp(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('휴대폰은 입력이 첫 화면이고, 적은 거래가 거래 탭에 보인다. 적던 것은 탭을 옮겨도 남는다', (tester) async {
    final repo = FakeRepo();
    await app(tester, repo);
    expect(amount, findsOneWidget);
    expect(find.byType(CategoryGrid), findsOneWidget);
    await tester.enterText(amount, '777');
    await tester.pumpAndSettle();
    await tester.tap(find.text('거래'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(amount, findsNothing);
    await tester.tap(find.text('입력'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.text('거래'));
    await tester.pumpAndSettle();
    expect(find.textContaining('777'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('테마 색: 보기만 하면 그대로, 단추를 눌러야 바뀌고 저장된다', (tester) async {
    await app(tester, FakeRepo());
    Color primary() => Theme.of(tester.element(find.byType(HomeShell, skipOffstage: false))).colorScheme.primary;
    final before = primary();
    Future<void> open() async {
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('settings.theme')), 200,
          scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
      await tester.ensureVisible(find.byKey(const ValueKey('settings.theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings.theme')));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.byTooltip('이전 색')); // 처음에서 뒤로 가면 마지막 색
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('theme.name'))).data, '회청색');
    await tester.tap(find.byKey(const ValueKey('theme.orange')));
    await tester.pumpAndSettle();
    expect(primary(), before);
    await tester.tap(find.byKey(const Key('theme.apply')));
    await tester.pumpAndSettle();
    expect(primary(), ThemeColor.orange.color);
    expect((await SharedPreferences.getInstance()).getString(ThemeColor.storageKey), 'orange');
    await tester.pumpWidget(const SizedBox());
  });

  test('테마 색은 흰 글자와 충분히 구별되고, 모르는 값은 기본색', () {
    for (final c in ThemeColor.values) {
      for (final b in Brightness.values) {
        final s = c.theme(b).colorScheme;
        double ratio(Color x, Color y) {
          final l = [x.computeLuminance(), y.computeLuminance()]..sort();
          return (l[1] + 0.05) / (l[0] + 0.05);
        }

        expect(ratio(s.primary, s.onPrimary), greaterThanOrEqualTo(4.5), reason: '${c.name} $b');
        expect(ratio(s.primary, s.surface), greaterThanOrEqualTo(4.5), reason: '${c.name} $b 바탕');
      }
    }
    expect(ThemeColor.fromName('없는 색'), ThemeColor.teal);
    expect(ThemeColor.fromName(null), ThemeColor.teal);
  });

  test('기본 분류에는 그림이 있고 직접 만든 분류에는 없다', () {
    for (final n in [...LedgerRepository.defaultExpenseCategories, ...LedgerRepository.defaultIncomeCategories]) {
      expect(categoryIcon(n), isNotNull, reason: n);
    }
    expect(categoryIcon('내가 만든 분류'), isNull);
  });
}
