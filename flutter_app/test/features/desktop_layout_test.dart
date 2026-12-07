import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/home_shell.dart' show isDesktop;
import 'package:money_book/features/accounts/accounts_page.dart';
import 'package:money_book/features/transactions/ledger_tabs.dart';
import 'package:money_book/features/transactions/transactions_page.dart';

import 'feature_test_helpers.dart';

/// Mac·Windows 화면 배치: 거래는 일일·월별, 달력은 따로 된 화면, 요약은 자산 화면.
void main() {
  testWidgets('거래 화면은 고른 보기만 탭으로 보여 준다', (tester) async {
    await pumpPage(tester, FakeRepo(), const TransactionsPage(tabs: [LedgerTab.daily, LedgerTab.monthly]),
        size: const Size(900, 900));
    final segments = tester.widget<SegmentedButton<LedgerTab>>(find.byType(SegmentedButton<LedgerTab>)).segments;
    expect(segments.map((s) => s.value), [LedgerTab.daily, LedgerTab.monthly]);
  });

  testWidgets('달력 하나뿐인 화면은 탭 줄 없이 달력을 보여 준다', (tester) async {
    await pumpPage(tester, FakeRepo(), const TransactionsPage(tabs: [LedgerTab.calendar]), size: const Size(900, 900));
    expect(find.byType(SegmentedButton<LedgerTab>), findsNothing);
    expect(find.byType(CalendarSection), findsOneWidget);
  });

  testWidgets('데스크톱 자산 화면에 월 요약이 있다', (tester) async {
    await pumpPage(tester, FakeRepo(), const AccountsPage(), size: const Size(900, 1400));
    expect(find.text('월 요약'), isDesktop ? findsOneWidget : findsNothing);
    if (isDesktop) {
      expect(find.byKey(const Key('accounts.summaryMonth')), findsOneWidget);
      expect(find.text('계좌 종류별 지출'), findsOneWidget);
      expect(find.text('예산'), findsOneWidget);
    }
  });
}
