import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/receipt/receipt_parser.dart';
import 'package:money_book/features/transactions/attachments.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';
import 'package:money_book/services/photo_tools.dart';
import 'package:money_book/services/receipt_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feature_test_helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
  ReceiptScan scan({bool ocr = true}) => ReceiptScan(
      photo: PreparedPhoto(full: png, thumbnail: png), lines: const ['합계 9,500'], draft: ReceiptDraft(amount: d('9500')), ocrAvailable: ocr);

  final toggle = find.byKey(const Key('receipt.keepPhoto'));
  bool on(WidgetTester t) => t.widget<SwitchListTile>(toggle).value;
  List<EditorPhoto> photos(WidgetTester t) =>
      t.widget<PhotoAttachmentsSection>(find.byType(PhotoAttachmentsSection, skipOffstage: false)).photos;
  const tall = Size(500, 1800);

  testWidgets('처음에는 사진을 저장하지 않고, 읽은 값만 채운다', (tester) async {
    expect(await ReceiptPhotoChoice.load(), isFalse);
    final repo = FakeRepo();
    await pumpPage(tester, repo, TransactionEditorPage(scan: scan()), size: tall);
    expect((on(tester), photos(tester).length), (false, 0));
    expect(tester.widget<TextField>(find.byKey(const Key('editor.amount'))).controller!.text, '9,500');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.txns.single.amount, d('9500'));
  });

  testWidgets('켜면 영수증 사진이 붙고 선택을 기억한다. 끄면 다시 빠진다', (tester) async {
    await pumpPage(tester, FakeRepo(), TransactionEditorPage(scan: scan()), size: tall);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect((on(tester), photos(tester).single.isReceipt), (true, true));
    expect(await ReceiptPhotoChoice.load(), isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect((on(tester), photos(tester).length), (false, 0));
    expect(await ReceiptPhotoChoice.load(), isFalse);
  });

  testWidgets('저장하기로 한 상태에서 사진을 지우면 스위치도 꺼지지만, 기억한 선택은 그대로다', (tester) async {
    await ReceiptPhotoChoice.save(true);
    await pumpPage(tester, FakeRepo(), TransactionEditorPage(scan: scan(), keepReceiptPhoto: true), size: tall);
    expect((on(tester), photos(tester).length), (true, 1));
    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pumpAndSettle();
    expect((on(tester), photos(tester).length), (false, 0));
    expect(await ReceiptPhotoChoice.load(), isTrue);
  });

  testWidgets('글자를 못 읽는 기기에서는 사진을 붙이는 것이 전부라 스위치 없이 붙인다', (tester) async {
    await pumpPage(tester, FakeRepo(), TransactionEditorPage(scan: scan(ocr: false)), size: tall);
    expect(toggle, findsNothing);
    expect(photos(tester), hasLength(1));
  });
}
