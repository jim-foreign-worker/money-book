import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/messages/card_message_parser.dart';
import 'package:money_book/core/money.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/message_matching.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/feature_test_helpers.dart';

/// 원화 카드의 해외 결제(USD 50 = 66,738원)와 외화 문자의 대조.
void main() {
  final day = LocalDay.of(2026, 12, 20)!;
  late FakeRepo repo;
  late String dollars;

  MessageDraft message(MessageDraftKind kind, {String amount = '50', CurrencyCode? currency, String merchant = 'AMAZON'}) => MessageDraft(
      kind: kind, amount: d(amount), currency: currency ?? CurrencyCode.usd, day: day, merchant: merchant, original: '$kind $amount $merchant');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repo = FakeRepo();
    final card = await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('0'));
    dollars = await repo.saveAccount(name: '달러 통장', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: d('0'));
    await repo.saveTransaction(TxnDraft(
        day: day, kind: TransactionKind.expense, amount: d('66738'), accountId: card, content: 'AMAZON', original: Money(d('50'), CurrencyCode.usd)));
  });

  bool found(MessageDraft draft, String? account) =>
      MessageMatching.approval(draft, day, account, repo.txns, accounts: {for (final a in repo.accounts) a.id: a}) != null;

  test('외화 승인 취소는 외화 금액과 가맹점으로 원래 해외 결제를 찾는다', () {
    expect(found(message(MessageDraftKind.cancel), null), isTrue);
    expect(found(message(MessageDraftKind.cancel), dollars), isTrue, reason: '달러 통장이 있어도 카드 결제를 찾는다');
    expect(found(message(MessageDraftKind.cancel, merchant: 'APPLE'), dollars), isFalse);
    expect(found(message(MessageDraftKind.cancel, amount: '51'), null), isFalse);
    expect(found(message(MessageDraftKind.cancel, currency: CurrencyCode.eur), null), isFalse);
  });

  test('같은 해외 결제의 외화 승인 문자는 중복으로 본다', () async {
    final matching = await MessageMatching.load();
    expect(matching.isDuplicate(message(MessageDraftKind.expense), day, null, repo.txns), isTrue);
    expect(matching.isDuplicate(message(MessageDraftKind.expense, merchant: 'APPLE'), day, dollars, repo.txns), isFalse);
    expect(matching.isDuplicate(message(MessageDraftKind.cancel), day, dollars, repo.txns), isFalse);
  });
}
