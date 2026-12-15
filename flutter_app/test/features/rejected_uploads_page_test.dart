import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/features/account/rejected_uploads_page.dart';
import 'package:money_book/ui/components.dart';

import 'feature_test_helpers.dart';

/// 서버가 받지 않은 변경: 무엇이 왜 빠졌는지 보여 주고, 다시 입력하거나 지운다.
void main() {
  final day = LocalDay.of(2026, 12, 5)!;

  void addRejectedExpense(FakeRepo repo, {String code = '42501'}) => repo.addRejected(
        table: 'transactions',
        op: 'put',
        code: code,
        data: {
          'id': 'tx1',
          'kind': 'expense',
          'day_number': day.dayNumber,
          'amount': '55000',
          'content': '저녁 식사',
          'account_id': repo.accounts.single.id,
        },
      );

  testWidgets('거부된 거래를 날짜·금액·내용과 쉬운 이유로 보여 주고, 지울 수 있다', (tester) async {
    final repo = FakeRepo();
    addRejectedExpense(repo);
    repo.addRejected(table: 'accounts', op: 'patch', code: '23503', data: {'name': '신한 체크카드'});
    await pumpPage(tester, repo, const RejectedUploadsPage(), size: const Size(500, 1200));

    expect(find.text('거래 (새로 만듦)'), findsOneWidget);
    expect(find.textContaining('55,000'), findsOneWidget);
    expect(find.textContaining('저녁 식사'), findsOneWidget);
    expect(find.textContaining('권한이 없습니다'), findsOneWidget);
    expect(find.text('계좌 (고침)'), findsOneWidget);
    expect(find.text('신한 체크카드'), findsOneWidget);
    expect(find.text('연결된 계좌나 분류가 서버에서 지워졌습니다.'), findsOneWidget);
    // 다시 입력은 새 거래에만.
    expect(find.text('다시 입력'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('rejected.delete.${repo.rejected.last.id}')));
    await tester.pumpAndSettle();
    expect(repo.rejected, hasLength(1));
    expect(find.text('계좌 (고침)'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('rejected.clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DestructiveButton, '모두 지우기'));
    await tester.pumpAndSettle();
    expect(repo.rejected, isEmpty);
    expect(find.text('서버가 받지 않은 변경이 없습니다'), findsOneWidget);
  });

  testWidgets('다시 입력하면 같은 내용으로 입력 화면이 열리고, 저장하면 목록에서 빠진다', (tester) async {
    final repo = FakeRepo();
    addRejectedExpense(repo, code: '23503');
    await pumpPage(tester, repo, const RejectedUploadsPage(), size: const Size(500, 1400));

    await tester.tap(find.text('다시 입력'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '55,000'), findsOneWidget);
    expect(find.widgetWithText(TextField, '저녁 식사'), findsOneWidget);

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    final saved = repo.txns.single;
    expect(saved.amount, Decimal.parse('55000'));
    expect(saved.content, '저녁 식사');
    expect(saved.day, day);
    expect(saved.kind, TransactionKind.expense);
    expect(repo.rejected, isEmpty);
  });

  testWidgets('알림 줄은 거부된 변경이 있을 때만 건수와 함께 보인다', (tester) async {
    final repo = FakeRepo();
    await pumpPage(tester, repo, const Scaffold(body: RejectedUploadsTile()));
    expect(find.byKey(const ValueKey('rejected.open')), findsNothing);

    addRejectedExpense(repo);
    addRejectedExpense(repo);
    await tester.pumpAndSettle();
    expect(find.text('서버가 받지 않은 변경 2건'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rejected.open')));
    await tester.pumpAndSettle();
    expect(find.byType(RejectedUploadsPage), findsOneWidget);
  });
}
