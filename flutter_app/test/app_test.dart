import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/app/money_book_app.dart';

void main() {
  testWidgets('앱이 뜨고 탭을 옮길 수 있다', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MoneyBookApp()));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.family_restroom), findsOneWidget);
  });
}
