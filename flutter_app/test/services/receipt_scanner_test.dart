import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/receipt/receipt_parser.dart';
import 'package:money_book/services/receipt_scanner.dart';

void main() {
  test('글자 조각을 같은 높이끼리 한 줄로 합치고 합계를 찾는다', () {
    // Mac Vision 이 영수증에서 돌려준 순서 그대로(위가 0, 0~1 좌표).
    ({String text, double top, double bottom, double left}) p(String text, double top, double left) =>
        (text: text, top: top, bottom: top + 0.06, left: left);
    final lines = ReceiptScanner.groupIntoLines([
      p('참치김밥', 0.36, 0.05), p('라면', 0.50, 0.05), p('합계', 0.64, 0.05), p('카드결제', 0.78, 0.05),
      p('1', 0.51, 0.5), p('1', 0.36, 0.5), p('4,500', 0.35, 0.7), p('5,000', 0.50, 0.7), p('9,500', 0.64, 0.7),
      p('9,500', 0.78, 0.7), p('김밥천국 강남점', 0.07, 0.05), p('2026-12-05 12:31', 0.21, 0.05),
    ]);
    expect(lines, ['김밥천국 강남점', '2026-12-05 12:31', '참치김밥 1 4,500', '라면 1 5,000', '합계 9,500', '카드결제 9,500']);
    final draft = ReceiptParser.parse(lines, today: LocalDay.of(2026, 12, 6)!);
    expect(draft.amount, Decimal.parse('9500'));
    expect(draft.amountSource, ReceiptAmountSource.totalKeyword);
    expect(draft.day, LocalDay.of(2026, 12, 5));
  });
}
