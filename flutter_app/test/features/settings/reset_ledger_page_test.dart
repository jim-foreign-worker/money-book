import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/features/settings/reset_ledger_page.dart';

import '../feature_test_helpers.dart';

class _Repo extends FakeRepo {
  final resets = <bool>[];
  final restores = <String>[];
  List<ResetBackup> backups = const [];
  @override
  Stream<List<ResetBackup>> watchResetBackups() => Stream.value(backups);
  @override
  Future<({int restored, int skipped})> restoreReset(String backupId, {String? photoFolder}) async {
    restores.add(backupId);
    return (restored: 11, skipped: 1);
  }

  @override
  Future<int> resettableTransactionCount() async => 12;
  @override
  Future<void> resetLedger({required bool everything, String Function(String ko)? name}) async => resets.add(everything);
}

void main() {
  Future<_Repo> pump(WidgetTester tester, {List<ResetBackup> backups = const []}) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo()..backups = backups;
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

  testWidgets('초기화한 것이 있으면 되돌릴 수 있고, 못 되돌린 건수를 알린다', (tester) async {
    final repo = await pump(tester, backups: [
      testResetBackup(id: 'b1', count: 12, at: '2026-12-25T03:00:00.000Z'),
    ]);
    expect(find.textContaining('까지 되돌릴 수 있습니다.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '기록 되돌리기'));
    await tester.pumpAndSettle();
    expect(repo.restores, isEmpty);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('기록 되돌리기')));
    // 앱 폴더 위치는 플랫폼에 묻는다(가짜 시간으로는 답이 오지 않는다).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(repo.restores, ['b1']);
    expect(find.text('거래 11건을 되돌렸습니다. 계좌가 없거나 권한이 없는 1건은 되돌리지 못했습니다.'), findsOneWidget);
  });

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
    expect(find.text('가계부를 초기화했습니다. 30일 안에 되돌릴 수 있습니다.'), findsOneWidget);
  });
}
