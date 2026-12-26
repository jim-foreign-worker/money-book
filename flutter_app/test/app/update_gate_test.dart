import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/update_gate.dart';
import 'package:money_book/services/app_update.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<Uri>> pump(WidgetTester tester, {required bool required, required void Function() onTap, bool opens = true}) async {
    final opened = <Uri>[];
    final update = AppUpdate(latest: '1.0.4', url: Uri.parse('https://apps.apple.com/app/id1'), required: required);
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => UpdateGate(
        check: () async => update,
        open: (url) async {
          opened.add(url);
          return opens;
        },
        child: child!,
      ),
      home: Scaffold(body: Align(alignment: Alignment.topLeft, child: TextButton(onPressed: onTap, child: const Text('화면')))),
    ));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('안내: 스토어를 열 수 있고, 나중에를 누르면 닫혀 앱을 쓴다', (tester) async {
    var taps = 0;
    final opened = await pump(tester, required: false, onTap: () => taps++);
    expect(find.text('새 버전이 나왔습니다'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update.open')));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'apps.apple.com');
    await tester.tap(find.byKey(const Key('update.later')));
    await tester.pumpAndSettle();
    expect(find.text('새 버전이 나왔습니다'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('appUpdate:dismissed'), '1.0.4');
    await tester.tap(find.text('화면'));
    expect(taps, 1);
  });

  testWidgets('강제: 닫을 수 없고 뒤의 화면을 누를 수 없다', (tester) async {
    var taps = 0;
    await pump(tester, required: true, onTap: () => taps++, opens: false);
    expect(find.text('업데이트가 필요합니다'), findsOneWidget);
    expect(find.byKey(const Key('update.later')), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(taps, 0);
    expect(find.text('업데이트가 필요합니다'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update.open')));
    await tester.pumpAndSettle();
    expect(find.textContaining('스토어를 열지 못했습니다'), findsOneWidget);
    expect(find.text('업데이트가 필요합니다'), findsOneWidget);
  });
}
