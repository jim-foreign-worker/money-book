import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/money_book_app.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('앱이 뜨고 탭을 옮길 수 있다', (tester) async {
    SharedPreferences.setMockInitialValues({'lastRateSyncDay': 999999});
    late Directory dir;
    late LedgerRepository repo;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('mb_app');
      repo = await openRepository(directory: dir.path);
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const MoneyBookApp(),
    ));
    // DB 스트림이 첫 값을 낼 때까지 실제 시간으로 기다린다.
    for (var i = 0; i < 50 && find.text('거래가 없습니다').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.text('거래가 없습니다'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.text('분류 관리'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      // 위젯 테스트 안에서는 close 가 끝나지 않을 때가 있어 시간 제한을 둔다.
      await repo.db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
  });
}
