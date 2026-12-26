import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/ui/components.dart';

/// 버튼을 누르면 되돌리기 안내를 띄우고, 불린 콜백을 [log] 에 남긴다.
Future<void> _show(WidgetTester tester, List<String> log) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showUndoMessage(context, '삭제했습니다', onUndo: () => log.add('undo'), onCommit: () => log.add('commit')),
          child: const Text('지우기'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('지우기'));
  await tester.pump();
}

void main() {
  testWidgets('되돌리기를 누르면 되살리고 지우지 않는다', (tester) async {
    final log = <String>[];
    await _show(tester, log);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(log, ['undo']);
  });

  testWidgets('그냥 두면 4초 뒤 사라지며 지우기가 확정된다', (tester) async {
    final log = <String>[];
    await _show(tester, log);
    await tester.pumpAndSettle(); // 올라오는 동작이 끝난 뒤부터 4초를 센다
    await tester.pump(const Duration(seconds: 3));
    expect(log, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('삭제했습니다'), findsNothing);
    expect(log, ['commit']);
  });

  testWidgets('이어서 또 지우면 앞의 것은 바로 확정된다', (tester) async {
    final log = <String>[];
    await _show(tester, log);
    await tester.tap(find.text('지우기'));
    await tester.pumpAndSettle();
    expect(log, ['commit']);
  });

  testWidgets('안내가 떠 있는 동안 앱을 떠나면 바로 확정하고 되돌리기를 치운다', (tester) async {
    final log = <String>[];
    await _show(tester, log);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(log, ['commit']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('삭제했습니다'), findsNothing);
    expect(log, ['commit'], reason: '한 번만 지운다');
  });

  testWidgets('PC 에서는 다른 창으로 옮겨 가도 되돌릴 수 있고, 앱을 끝내면 확정한다', (tester) async {
    final log = <String>[];
    await _show(tester, log);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(log, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.binding.handleRequestAppExit();
    expect(log, ['commit']);
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.desktop());
}
