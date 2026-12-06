// Swift ReconcileTests.swift 를 옮긴 것. 두 구현이 같은 결과를 내야 한다.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/reconcile/bank_statement.dart';
import 'package:money_book/core/reconcile/ledger_reconciler.dart';
import 'package:money_book/core/reconcile/merchant_rule.dart';
import 'package:money_book/core/reconcile/refund_offsetter.dart';
import 'package:money_book/core/reconcile/statement_validation.dart';

LocalDay d(String iso) => LocalDay.tryParseIso(iso)!;
Decimal n(num v) => Decimal.parse(v.toString());

typedef Spec = (String day, String detail, num withdrawal, num deposit, String reference);

/// 행 목록으로 잔액이 이어지는 명세서를 만든다.
BankStatement statement(Decimal opening, List<Spec> specs, {String fileName = 's.xlsx'}) {
  var balance = opening;
  final rows = <StatementRow>[];
  for (var index = 0; index < specs.length; index++) {
    final spec = specs[index];
    balance += n(spec.$4) - n(spec.$3);
    rows.add(StatementRow(
      id: index,
      postedDay: d(spec.$1),
      detail: spec.$2,
      reference: spec.$5,
      withdrawal: n(spec.$3),
      deposit: n(spec.$4),
      balance: balance,
    ));
  }
  return BankStatement(
    fileName: fileName,
    opening: opening,
    rows: rows,
    declaredPeriod: TechcombankStatementParser.declaredPeriod(fileName: fileName),
  );
}

void main() {
  group('Reconcile', () {
    // T1·T2: 결제 직후 부분 환불 → 순액 1행, 짝 없는 환불 0건.
    test('partialRefundNets', () {
      final s = statement(n(1000000), [
        ('2026-11-13', 'MOCA.,CORP TID 31000010 NGAY 13/11/2026', 61000, 0, 'FT1'),
        ('2026-11-13', 'HOAN TRA MOCA NGAY 13/11/2026', 0, 2000, 'FT2'),
        ('2026-11-23', 'MOCA.,CORP TID 31000010', 69000, 0, 'FT3'),
        ('2026-11-23', 'HOAN TRA MOCA', 0, 9000, 'FT4'),
      ]);
      final r = RefundOffsetter.offset(s);
      expect(r.expenses.map((l) => l.row.withdrawal), [n(59000), n(60000)]);
      expect(r.unmatchedRefunds, isEmpty);
      expect(r.difference, Decimal.zero);
      expect(r.pairs.map((p) => p.rule), [OffsetRule.partialRefund, OffsetRule.partialRefund]);
    });

    // T3: 같은 금액 2건 중 1건만 환불 → 1건만 남는다.
    test('refundConsumesOnlyOne', () {
      final s = statement(n(500000), [
        ('2026-11-13', '.OP*Green SM NGAY 13/11/2026', 24000, 0, 'FT1'),
        ('2026-11-13', '.OP*Green SM NGAY 13/11/2026', 24000, 0, 'FT2'),
        ('2026-11-14', 'K MARKET', 10000, 0, 'FT3'),
        ('2026-11-16', 'HOAN TRA NGAY 13/11/2026', 0, 24000, 'FT4'),
      ]);
      final r = RefundOffsetter.offset(s);
      expect(r.expenses.map((l) => l.row.withdrawal), [n(24000), n(10000)]);
      expect(r.difference, Decimal.zero);
    });

    // T4: 같은 날 같은 금액 6건 + 환불 2건 → 4건 남고, 같은 실거래일이 우선.
    test('refundPrefersSameTradeDay', () {
      final specs = <Spec>[
        for (var i = 1; i <= 6; i++) ('2026-10-28', 'MOCA NGAY 28/10/2026', 33000, 0, 'FT$i'),
      ];
      specs.insert(0, ('2026-10-27', 'MOCA NGAY 27/10/2026', 33000, 0, 'FT0'));
      specs.addAll([
        ('2026-10-29', 'HOAN TRA NGAY 27/10/2026', 0, 33000, 'FT7'),
        ('2026-10-29', 'HOAN TRA NGAY 28/10/2026', 0, 33000, 'FT8'),
      ]);
      final r = RefundOffsetter.offset(statement(n(1000000), specs));
      expect(r.expenses.length, 5);
      expect(r.expenses.any((l) => l.row.reference == 'FT0'), isFalse); // 27일 결제가 27일 환불과 짝
      expect(r.difference, Decimal.zero);
    });

    test('sameReferenceCancel', () {
      final s = statement(n(100000), [
        ('2026-11-01', 'SHOPEE', 50000, 0, 'FT99'),
        ('2026-11-05', 'TRA SOAT CREDIT', 0, 50000, 'FT99\\TTT'),
      ]);
      final r = RefundOffsetter.offset(s);
      expect(r.lines, isEmpty);
      expect(r.pairs.first.rule, OffsetRule.sameReference);
      expect(r.cleanClosing, n(100000));
      expect(r.difference, Decimal.zero);
    });

    test('unmatchedRefundIsReported', () {
      final r = RefundOffsetter.offset(statement(n(0), [('2026-11-16', 'HOAN TRA', 0, 379332, 'FT1')]));
      expect(r.unmatchedRefunds.length, 1);
      expect(r.difference, Decimal.zero);
    });

    test('cleanBalanceColumn', () {
      final r = RefundOffsetter.offset(statement(n(1000), [
        ('2026-11-01', 'A', 100, 0, '1'),
        ('2026-11-01', 'B', 300, 0, '2'),
        ('2026-11-01', 'HOAN TRA', 0, 300, '3'),
        ('2026-11-02', 'C', 0, 50, '4'),
      ]));
      expect(r.lines.map((l) => l.cleanBalance), [n(900), n(950)]);
    });

    // T11: 기초잔액 + 첫 입금 ≠ 첫 행 잔액 → 잔액 체인 오류.
    test('chainBreakDetected', () {
      final s = BankStatement(fileName: '9월', opening: n(6657548), rows: [
        StatementRow(id: 0, postedDay: d('2026-09-03'), detail: 'transfer', deposit: n(293227), balance: n(5838075)),
        StatementRow(id: 1, postedDay: d('2026-09-04'), detail: 'KFC', withdrawal: n(38075), balance: n(5800000)),
      ]);
      final breaks = StatementValidator.chainBreaks(s);
      expect(breaks.length, 1);
      expect(breaks[0].gap, n(-1112700));
    });

    // T12: 기간은 이어지는데 잔액이 점프 → 명세서 결손. 기간이 비면 파일 미보유.
    test('gapKinds', () {
      final sep =
          statement(n(1000000), [('2026-09-29', 'x', 10000, 0, 'a')], fileName: 'SaoKeTK_01092026_30092026');
      final oct = statement(n(231000), [('2026-10-01', 'y', 1000, 0, 'b')], fileName: 'SaoKeTK_01102026_31102026');
      final dec = statement(oct.closing - n(5), [('2026-12-02', 'z', 1000, 0, 'c')],
          fileName: 'SaoKeTK_01122026_31122026');
      final gaps = StatementValidator.gaps([dec, sep, oct]);
      expect(gaps.map((g) => g.kind), [StatementGapKind.statementDefect, StatementGapKind.missingFile]);
      expect(gaps[0].jump, n(-759000));
    });

    // T15: 같은 파일명의 다른 기간이 와도 거래번호로 판단한다.
    test('duplicateByReference', () {
      final s = statement(n(0), [('2026-11-25', 'a', 1, 0, 'FT1'), ('2026-11-26', 'b', 1, 0, 'FT2')],
          fileName: 'SaoKeTK_24112026_30112026');
      expect(StatementValidator.duplicates(s, known: {'FT1', 'FT2', 'FT3'}).isFullDuplicate, isTrue);
      expect(StatementValidator.duplicates(s, known: {'FT1'}).newCount, 1);
      expect(BankStatement.merged([s, s])?.rows.length, 2);
    });

    // T8: 은행 1건 476,400 = 가계부 8줄.
    test('subsetSumMatchesEightLines', () {
      final bank = [
        StatementRow(
            id: 0,
            postedDay: d('2026-11-15'),
            tradeDay: d('2026-11-14'),
            detail: 'VNPAY*WINCOMMERCE',
            withdrawal: n(476400)),
      ];
      const amounts = [187700, 81000, 69000, 45900, 42000, 20000, 15900, 14900];
      final ledger = amounts.map((a) => LedgerEntry(day: d('2026-11-14'), amount: n(a), content: '품목')).toList();
      ledger.add(LedgerEntry(day: d('2026-11-14'), amount: n(33000), content: '다른 것'));
      final r = LedgerReconciler.reconcile(expenses: bank, ledger: ledger, minorUnits: 0);
      expect(r.matches.length, 1);
      expect(r.matches[0].method, LedgerMatchMethod.subsetSum);
      expect(r.matches[0].entries.length, 8);
      expect(r.ledgerOnly.map((o) => o.entry.amount), [n(33000)]);
    });

    test('oneToOneAscendingAndClassification', () {
      final bank = [
        StatementRow(id: 0, postedDay: d('2026-11-10'), detail: 'K MARKET', withdrawal: n(50000)),
        StatementRow(id: 1, postedDay: d('2026-11-11'), detail: 'K MARKET', withdrawal: n(50000)),
        StatementRow(id: 2, postedDay: d('2026-11-12'), detail: 'MPGS BEGROUP', withdrawal: n(70000)),
        StatementRow(id: 3, postedDay: d('2026-11-13'), detail: 'LOTTE MALL', withdrawal: n(61000)),
      ];
      final ledger = [
        LedgerEntry(day: d('2026-11-10'), amount: n(50000), content: '마트'),
        LedgerEntry(day: d('2026-11-11'), amount: n(50000), content: '마트'),
        LedgerEntry(day: d('2026-11-13'), amount: n(59000), content: '오기입'),
        LedgerEntry(day: d('2026-12-02'), amount: n(9000), content: '다음 달'),
      ];
      final r = LedgerReconciler.reconcile(expenses: bank, ledger: ledger, minorUnits: 0);
      expect(r.matches.length, 2);
      expect(r.bankOnly.map((b) => b.kind).toSet(),
          {BankOnlyKind.companyExpenseCandidate, BankOnlyKind.missingInLedger});
      final suspicious = r.ledgerOnly.where((o) => o.kind == LedgerOnlyKind.suspicious).firstOrNull;
      expect(suspicious?.entry.amount, n(59000));
      expect(suspicious?.similarBank.firstOrNull?.withdrawal, n(61000));
      expect(r.ledgerOnly.any((o) => o.kind == LedgerOnlyKind.outOfRange && o.entry.amount == n(9000)), isTrue);
    });

    test('techcombankParser', () {
      List<String> row(Map<int, String> cells) {
        final r = List.filled(44, '');
        cells.forEach((k, v) => r[k - 1] = v);
        return r;
      }

      final table = List<List<String>>.generate(5, (_) => []);
      table.add(['', 'Số dư đầu kỳ / Opening balance', '', '1,000,000']);
      table.addAll(List.generate(26, (_) => <String>[]));
      table.add(row({
        2: '13/11/2026',
        7: 'MOCA',
        18: 'MOCA.,CORP NGAY 12/11/2026',
        22: 'FT123',
        32: '61,000',
        38: 'None',
        43: '939,000',
      }));
      table.add(row({2: '14/11/2026', 18: 'Tra lai so du', 22: 'FT124', 38: '247', 43: '939,247'}));
      expect(TechcombankStatementParser.looksLike(table), isTrue);
      final s = TechcombankStatementParser.parse(table: table, fileName: 'SaoKeTK_01112026_30112026.xlsx');
      expect(s.opening, n(1000000));
      expect(s.rows.length, 2);
      expect(s.rows[0].tradeDay, d('2026-11-12'));
      expect(s.rows[0].withdrawal, n(61000));
      expect(s.rows[1].deposit, n(247));
      expect(s.closing, n(939247));
      expect(StatementValidator.chainBreaks(s), isEmpty);
      expect(s.declaredPeriod, DayRange(d('2026-11-01'), d('2026-11-30')));
    });

    test('merchantRules', () {
      final grab = StatementRow(id: 0, postedDay: d('2026-11-01'), detail: 'MOCA.,CORP TID 31000010', withdrawal: n(1));
      final refund =
          StatementRow(id: 1, postedDay: d('2026-11-01'), detail: 'MOCA.,CORP TID 31000002', withdrawal: n(1));
      expect(MerchantRule.match(grab, MerchantRule.defaults)?.isCompanyExpenseCandidate, isTrue);
      expect(MerchantRule.match(refund, MerchantRule.defaults)?.category, 'MOCA 환불 전표');
    });
  });
}
