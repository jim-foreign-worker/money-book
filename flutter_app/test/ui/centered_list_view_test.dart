import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/ui/components.dart';

Future<Rect> _rowRect(WidgetTester tester, Size screen) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(
    home: Scaffold(body: CenteredListView(maxWidth: 760, children: [SizedBox(key: Key('row'), height: 40)])),
  ));
  return tester.getRect(find.byKey(const Key('row')));
}

void main() {
  testWidgets('넓은 화면(iPad 가로)에서는 가운데 최대 폭으로 모은다', (tester) async {
    final rect = await _rowRect(tester, const Size(1376, 1032));
    expect(rect.width, 760);
    expect(rect.left, (1376 - 760) / 2);
  });

  testWidgets('좁은 화면(휴대폰)에서는 꽉 채운다', (tester) async {
    final rect = await _rowRect(tester, const Size(390, 844));
    expect(rect.width, 390);
    expect(rect.left, 0);
  });
}
