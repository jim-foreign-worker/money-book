import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';

import 'feature_test_helpers.dart';

/// 환전 이체: 은행 고시 환율과 수수료.
void main() {
  final day = LocalDay.of(2026, 12, 5)!;

  Future<(FakeRepo, String usd, String krw, Txn)> setUp({required bool fromUsd, required String amount, required String incoming}) async {
    final repo = FakeRepo();
    final krw = repo.accounts.single.id;
    final usd = await repo.saveAccount(name: '달러 통장', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: Decimal.parse('1000'));
    final id = await repo.saveTransaction(TxnDraft(
        day: day,
        kind: TransactionKind.transfer,
        amount: Decimal.parse(amount),
        accountId: fromUsd ? usd : krw,
        counterAccountId: fromUsd ? krw : usd,
        incomingAmount: Decimal.parse(incoming)));
    return (repo, usd, krw, repo.txns.firstWhere((t) => t.id == id));
  }

  String text(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('고시 환율을 넣으면 입금액을 채우고, 실제 환율과 차이를 보여 주며, 수수료는 딸린 지출로 저장한다', (tester) async {
    final (repo, usd, _, item) = await setUp(fromUsd: true, amount: '100', incoming: '137000');
    await pumpPage(tester, repo, TransactionEditorPage(item: item), size: const Size(500, 1400));
    expect(find.text('1 USD = '), findsOneWidget);
    expect(find.text('실제 적용 환율: 1 USD = 1,370 KRW'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('editor.rate')), '1385');
    await tester.pump();
    expect(text(tester, 'editor.incoming'), '138,500');

    // 통장에 실제로 들어온 금액으로 고치면, 고시 환율과의 차이가 환전 비용으로 보인다.
    await tester.enterText(find.byKey(const Key('editor.incoming')), '137000');
    await tester.pump();
    final summary = tester.widget<Text>(find.byKey(const Key('editor.rateSummary'))).data!;
    expect(summary, contains('1 USD = 1,370 KRW'));
    expect(summary, contains('1,500'));
    expect(summary, contains('적게 받았습니다'));

    await tester.enterText(find.byKey(const Key('editor.fee')), '2');
    await tester.pump();
    expect(find.byKey(const Key('editor.feeFrom')), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    final saved = repo.txns.firstWhere((t) => t.id == item.id);
    expect(saved.quotedRate, Decimal.parse('1385'));
    expect(saved.quotedRateUnit, CurrencyCode.usd);
    expect(saved.incomingAmount, Decimal.parse('137000'));
    final fee = (await repo.feeOf(item.id))!;
    expect((fee.kind, fee.amount, fee.accountId, fee.content), (TransactionKind.expense, Decimal.parse('2'), usd, '환전 수수료'));
  });

  testWidgets('원화에서 달러로 바꿀 때도 1 USD 기준으로 적고, 나눠서 입금액을 채운다', (tester) async {
    final (repo, _, _, item) = await setUp(fromUsd: false, amount: '1385000', incoming: '990');
    await pumpPage(tester, repo, TransactionEditorPage(item: item), size: const Size(500, 1400));
    expect(find.text('1 USD = '), findsOneWidget);
    await tester.enterText(find.byKey(const Key('editor.rate')), '1385');
    await tester.pump();
    expect(text(tester, 'editor.incoming'), '1,000');

    // 방향을 바꾸면 숫자도 뒤집는다.
    await tester.tap(find.byKey(const Key('editor.rateFlip')));
    await tester.pump();
    expect(find.text('1 KRW = '), findsOneWidget);
    expect(text(tester, 'editor.rate'), '0.000722');
  });

  testWidgets('수수료가 있는 이체를 다시 열면 수수료와 빠진 계좌가 보이고, 지우면 수수료 지출도 지운다', (tester) async {
    final (repo, _, krw, item) = await setUp(fromUsd: true, amount: '100', incoming: '137000');
    await repo.setTransferFee(item.id, amount: Decimal.parse('3000'), accountId: krw, day: day, content: '환전 수수료');
    await pumpPage(tester, repo, TransactionEditorPage(item: item), size: const Size(500, 1400));
    expect(text(tester, 'editor.fee'), '3,000');
    final from = tester.widget<SegmentedButton<bool>>(find.byKey(const Key('editor.feeFrom')));
    expect(from.selected, {true}, reason: '입금(원화) 계좌에서 빠졌다');

    await tester.enterText(find.byKey(const Key('editor.fee')), '');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(await repo.feeOf(item.id), isNull);
  });

  testWidgets('환급 예정: 지출에만 스위치가 보이고, 켜서 저장하면 표시된다', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single.id;
    final id = await repo.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.parse('1500'), accountId: cash));
    await pumpPage(tester, repo, TransactionEditorPage(item: repo.txns.firstWhere((t) => t.id == id)), size: const Size(500, 1400));
    final toggle = find.byKey(const Key('editor.refundPending'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.txns.firstWhere((t) => t.id == id).refundPending, isTrue);
  });

  testWidgets('환급 예정: 이체에는 스위치가 없다', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single.id;
    final transfer = await repo.saveTransaction(TxnDraft(
        day: day, kind: TransactionKind.transfer, amount: Decimal.parse('1'), accountId: cash,
        counterAccountId: await repo.saveAccount(name: '통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.zero)));
    await pumpPage(tester, repo, TransactionEditorPage(item: repo.txns.firstWhere((t) => t.id == transfer)),
        size: const Size(500, 1400));
    expect(find.byKey(const Key('editor.refundPending')), findsNothing);
  });
}
