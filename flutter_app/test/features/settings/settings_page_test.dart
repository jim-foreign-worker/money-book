import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/features/settings/settings_page.dart';
// ignore: deprecated_member_use
import 'package:powersync/sqlite3_common.dart' show ResultSet;

Household _household() => Household(ResultSet(['id', 'name', 'base_currency'], null, [
      ['h1', '내 가계부', 'KRW'],
    ]).first);

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('설정 화면 ($size)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [householdProvider.overrideWith((ref) => Stream.value(_household()))],
        child: const MaterialApp(home: SettingsPage()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('분류 관리'), findsOneWidget);
      expect(find.text('엑셀 · 은행 명세서 대사'), findsOneWidget);
      expect(find.text('기준 통화'), findsOneWidget);
      expect(find.text('준비 중'), findsOneWidget);
    });
  }
}
