import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/features/settings/reset_ledger_page.dart';

import '../feature_test_helpers.dart';

class _Repo extends FakeRepo {
  final resets = <bool>[];
  @override
  Future<int> resettableTransactionCount() async => 12;
  @override
  Future<void> resetLedger({required bool everything, String Function(String ko)? name}) async => resets.add(everything);
}

void main() {
  Future<_Repo> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo();
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        locale: const Locale('ko'),
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const ResetLedgerPage())),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    return repo;
  }

  final confirm = find.widgetWithText(FilledButton, '초기화');

  testWidgets('두 번 확인해야 지우고, 끝나면 화면을 닫는다', (tester) async {
    final repo = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('reset.run')));
    await tester.pumpAndSettle();
    expect(find.text('거래 12건을 지웁니다.'), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.resets, isEmpty);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(repo.resets, isEmpty);

    await tester.tap(find.byKey(const ValueKey('reset.everything')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reset.run')));
    await tester.pumpAndSettle();
    expect(find.text('거래 12건과 계좌·예산·고정 지출을 지웁니다.'), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.resets, [true]);
    expect(find.byType(ResetLedgerPage), findsNothing);
    expect(find.text('가계부를 초기화했습니다'), findsOneWidget);
  });
}
