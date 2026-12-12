// Swift CardMessageParserTests.swift 를 옮긴 것. 두 구현이 같은 결과를 내야 한다.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/messages/card_message_parser.dart';
import 'package:uuid/uuid.dart';

Decimal d(String s) => Decimal.parse(s);

final today = LocalDay.tryParseIso('2026-12-06')!;
const _uuid = Uuid();

void main() {
  group('CardMessageParser', () {
    test('samsungStyleMultiLine', () {
      final draft = CardMessageParser.parse('[Web발신]\nS카드(0*1*)\n9/20 15:10\n950,000원\nA호텔 사용', today: today)!;
      expect(draft.kind, MessageDraftKind.expense);
      expect(draft.amount, d('950000'));
      expect(draft.currency, CurrencyCode.krw);
      expect(draft.day?.iso, '2026-09-20');
      expect(draft.merchant, 'A호텔');
      expect(draft.issuer, 'S카드');
      expect(draft.cardDigits, '01');
    });

    test('kbMultiLineSkipsCumulative', () {
      final draft = CardMessageParser.parse('''
[Web발신]
KB국민카드1234승인
홍*동
12,000원 일시불
12/05 14:22
스타벅스강남
누적1,234,567원''', today: today)!;
      expect(draft.amount, d('12000'));
      expect(draft.day?.iso, '2026-12-05');
      expect(draft.merchant, '스타벅스강남');
      expect(draft.cardDigits, '1234');
    });

    test('shinhanSingleLine', () {
      final draft = CardMessageParser.parse(
          '[Web발신] 신한카드(1234)승인 홍*동 8,500원(일시불)12/01 12:30 김밥천국 누적300,000원',
          today: today)!;
      expect(draft.amount, d('8500'));
      expect(draft.day?.iso, '2026-12-01');
      expect(draft.merchant, '김밥천국');
      expect(draft.issuer, '신한카드');
    });

    test('cancelIsCancel', () {
      final draft = CardMessageParser.parse('현대카드 승인취소\n홍*동\n30,000원\n11/28 10:00\n쿠팡', today: today)!;
      expect(draft.kind, MessageDraftKind.cancel);
      expect(draft.amount, d('30000'));
    });

    test('bankDepositWithoutWon', () {
      final draft =
          CardMessageParser.parse('[KB]11/25 09:00\n123456**789\n홍길동\n입금\n3,000,000\n잔액5,000,000', today: today)!;
      expect(draft.kind, MessageDraftKind.income);
      expect(draft.amount, d('3000000'));
      expect(draft.issuer, 'KB');
      expect(draft.day?.iso, '2026-11-25');
    });

    test('decemberMessageInJanuaryIsLastYear', () {
      final draft =
          CardMessageParser.parse('S카드\n12/30 10:00\n5,000원\n편의점', today: LocalDay.tryParseIso('2027-01-02')!)!;
      expect(draft.day?.iso, '2026-12-30');
    });

    test('vietnameseBankSMS', () {
      final draft = CardMessageParser.parse(
          'Techcombank: TK 1903xxxx5678 -59,000 VND luc 05/12/26 14:22. SD: 1,000,000 VND. ND: STARBUCKS LIEU GIAI',
          today: today)!;
      expect(draft.kind, MessageDraftKind.expense);
      expect(draft.amount, d('59000'));
      expect(draft.currency, CurrencyCode.vnd);
      expect(draft.day?.iso, '2026-12-05');
      expect(draft.merchant, 'STARBUCKS LIEU GIAI');
      expect(draft.issuer, 'Techcombank');
      expect(draft.cardDigits, '5678');
    });

    test('vietnameseIncomeDotSeparators', () {
      final draft = CardMessageParser.parse('VCB: TK 0011 +20.000.000VND 01/12/2026 ND: luong thang 11', today: today)!;
      expect(draft.kind, MessageDraftKind.income);
      expect(draft.amount, d('20000000'));
    });

    test('splitsManyMessages', () {
      const text = '''
[Web발신]
S카드(0*1*)
9/20 15:10
950,000원
A호텔 사용
[Web발신]
신한카드(1234)승인 홍*동 8,500원(일시불)12/01 12:30 김밥천국

안녕하세요 광고입니다''';
      final drafts = CardMessageParser.parseMany(text, today: today);
      expect(drafts.length, 2);
      expect(drafts.map((x) => x.amount).toList(), [d('950000'), d('8500')]);
    });

    test('alertDetection', () {
      expect(CardMessageParser.looksLikeAlert('신한카드(1234)승인 홍*동 8,500원 12/01 12:30 김밥천국'), isTrue);
      expect(CardMessageParser.looksLikeAlert('TK 1234 -59,000 VND 05/12/26'), isTrue);
      expect(CardMessageParser.looksLikeAlert('커피 4,000원'), isFalse);
      expect(CardMessageParser.looksLikeAlert('택시 59.000đ'), isFalse);
    });

    test('noAmountIsNil', () {
      expect(CardMessageParser.parse('인증번호 [123456]을 입력하세요', today: today), isNull);
    });
  });

  group('QuickEntryParser', () {
    const cases = [
      ('커피 4,000원', '커피', '4000', 'KRW'),
      ('점심 12000', '점심', '12000', ''),
      ('택시 59.000đ', '택시', '59000', 'VND'),
      ('4,500 김밥', '김밥', '4500', ''),
      ('주유 5만원', '주유', '50000', 'KRW'),
      (r'lunch $12.50', 'lunch', '12.5', 'USD'),
      ('9,000원 커피 2잔', '커피 2잔', '9000', 'KRW'),
      ('2인 점심 30,000원', '2인 점심', '30000', 'KRW'),
      // 중국어·일본어·태국어 화면의 입력 예시
      ('コーヒー 500円', 'コーヒー', '500', 'JPY'),
      ('咖啡 25元', '咖啡', '25', 'CNY'),
      ('打车 30块', '打车', '30', 'CNY'),
      ('กาแฟ 60 บาท', 'กาแฟ', '60', 'THB'),
      ('กาแฟ ฿60', 'กาแฟ', '60', 'THB'),
      ('กาแฟ 4,000 วอน', 'กาแฟ', '4000', 'KRW'),
      ('咖啡 4000韩元', '咖啡', '4000', 'KRW'),
      ('コーヒー 4,000ウォン', 'コーヒー', '4000', 'KRW'),
      // 인도네시아어·러시아어·스페인어·포르투갈어·튀르키예어 화면의 입력 예시
      ('kopi Rp25.000', 'kopi', '25000', 'IDR'),
      ('kopi 25 ribu', 'kopi', '25000', 'IDR'),
      ('кофе 300 ₽', 'кофе', '300', 'RUB'),
      ('кофе 300 руб', 'кофе', '300', 'RUB'),
      ('café 3 €', 'café', '3', 'EUR'),
      ('café R\$ 8', 'café', '8', 'BRL'),
      ('kahve 60 TL', 'kahve', '60', 'TRY'),
      ('kahve ₺60', 'kahve', '60', 'TRY'),
      // 소수점 쉼표(유럽·남미·러시아 등)
      ('café 3,50 €', 'café', '3.5', 'EUR'),
      ('café R\$ 8,50', 'café', '8.5', 'BRL'),
      ('кофе 1.234,56 ₽', 'кофе', '1234.56', 'RUB'),
      ('lunch \$1,234.56', 'lunch', '1234.56', 'USD'),
      ('kahve 12,5 TL', 'kahve', '12.5', 'TRY'),
    ];
    for (final (input, content, amount, currency) in cases) {
      test('parses "$input"', () {
        final result = QuickEntryParser.parse(input)!;
        expect(result.content, content);
        expect(result.amount, d(amount));
        expect(result.currency?.code ?? '', currency);
      });
    }

    test('noNumber', () {
      expect(QuickEntryParser.parse('커피'), isNull);
    });
  });

  group('MessageAccountMatcher', () {
    final shinhan = MessageAccountCandidate(id: _uuid.v4(), name: '신한카드', currency: CurrencyCode.krw);
    final kb = MessageAccountCandidate(id: _uuid.v4(), name: '국민 1234', currency: CurrencyCode.krw);
    final tcb = MessageAccountCandidate(id: _uuid.v4(), name: 'Techcombank_VN', currency: CurrencyCode.vnd);
    MessageDraft draft(CurrencyCode currency,
            {MessageDraftKind kind = MessageDraftKind.expense, String? issuer, String? cardDigits}) =>
        MessageDraft(kind: kind, amount: Decimal.one, currency: currency, issuer: issuer, cardDigits: cardDigits);

    test('byIssuerDigitsAndCurrency', () {
      final accounts = [shinhan, kb, tcb];
      expect(MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: '신한카드'), accounts), shinhan.id);
      expect(MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: 'KB국민카드', cardDigits: '1234'), accounts),
          kb.id);
      expect(MessageAccountMatcher.match(draft(CurrencyCode.vnd), accounts), tcb.id);
      expect(MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: '현대카드'), accounts), isNull);
    });

    test('shortIssuerDoesNotMatchUnrelatedAccount', () {
      final cash = MessageAccountCandidate(id: _uuid.v4(), name: 'Cash', currency: CurrencyCode.krw);
      final samsung = MessageAccountCandidate(id: _uuid.v4(), name: '삼성', currency: CurrencyCode.krw, isCard: true);
      // 'S카드' → 's' 한 글자는 이름 비교에 쓰지 않는다.
      expect(MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: 'S카드'), [cash, samsung]), isNull);
    });

    test('cardMessageGoesToCardAccountNotBank', () {
      final bank = MessageAccountCandidate(id: _uuid.v4(), name: '신한은행', currency: CurrencyCode.krw);
      final card = MessageAccountCandidate(id: _uuid.v4(), name: '신한 체크', currency: CurrencyCode.krw, isCard: true);
      expect(MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: '신한카드'), [bank, card]), card.id);
      // 카드 계좌가 없으면 은행 계좌로 보내지 않는다.
      expect(
          MessageAccountMatcher.match(draft(CurrencyCode.krw, issuer: '신한카드'),
              [bank, MessageAccountCandidate(id: _uuid.v4(), name: '현금', currency: CurrencyCode.krw)]),
          isNull);
      // 은행 문자는 은행 계좌로.
      expect(
          MessageAccountMatcher.match(
              draft(CurrencyCode.krw, kind: MessageDraftKind.income, issuer: '신한은행'), [bank, card]),
          bank.id);
    });
  });

  group('VNDIssuer', () {
    final today = LocalDay.of(2026, 12, 6)!;

    test('shortBankNameNeedsWordBoundary', () {
      final draft = CardMessageParser.parse('Shinhan: TK 1234 -50,000 VND 05/12/26, December statement. ND: grab',
          today: today)!;
      expect(draft.issuer, 'Shinhan');
      final mb = CardMessageParser.parse('MB: TK 9876 +1,000,000 VND 05/12/26 ND: luong', today: today)!;
      expect(mb.issuer, 'MB');
    });
  });
}
