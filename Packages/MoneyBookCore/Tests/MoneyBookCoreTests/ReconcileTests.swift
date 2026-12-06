import Foundation
import Testing
@testable import MoneyBookCore

private func d(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }

/// 행 목록으로 잔액이 이어지는 명세서를 만든다.
private func statement(_ opening: Decimal, _ specs: [(String, String, Decimal, Decimal, String)],
                       fileName: String = "s.xlsx") -> BankStatement {
    var balance = opening
    let rows = specs.enumerated().map { index, spec -> StatementRow in
        balance += spec.3 - spec.2
        return StatementRow(id: index, postedDay: d(spec.0), detail: spec.1, reference: spec.4,
                            withdrawal: spec.2, deposit: spec.3, balance: balance)
    }
    return BankStatement(fileName: fileName, opening: opening, rows: rows,
                         declaredPeriod: TechcombankStatementParser.declaredPeriod(fileName: fileName))
}

@Suite struct ReconcileTests {
    // T1·T2: 결제 직후 부분 환불 → 순액 1행, 짝 없는 환불 0건.
    @Test func partialRefundNets() {
        let s = statement(1_000_000, [
            ("2026-11-13", "MOCA.,CORP TID 31000010 NGAY 13/11/2026", 61_000, 0, "FT1"),
            ("2026-11-13", "HOAN TRA MOCA NGAY 13/11/2026", 0, 2_000, "FT2"),
            ("2026-11-23", "MOCA.,CORP TID 31000010", 69_000, 0, "FT3"),
            ("2026-11-23", "HOAN TRA MOCA", 0, 9_000, "FT4"),
        ])
        let r = RefundOffsetter.offset(s)
        #expect(r.expenses.map(\.row.withdrawal) == [59_000, 60_000])
        #expect(r.unmatchedRefunds.isEmpty)
        #expect(r.difference == 0)
        #expect(r.pairs.map(\.rule) == [.partialRefund, .partialRefund])
    }

    // T3: 같은 금액 2건 중 1건만 환불 → 1건만 남는다.
    @Test func refundConsumesOnlyOne() {
        let s = statement(500_000, [
            ("2026-11-13", ".OP*Green SM NGAY 13/11/2026", 24_000, 0, "FT1"),
            ("2026-11-13", ".OP*Green SM NGAY 13/11/2026", 24_000, 0, "FT2"),
            ("2026-11-14", "K MARKET", 10_000, 0, "FT3"),
            ("2026-11-16", "HOAN TRA NGAY 13/11/2026", 0, 24_000, "FT4"),
        ])
        let r = RefundOffsetter.offset(s)
        #expect(r.expenses.map(\.row.withdrawal) == [24_000, 10_000])
        #expect(r.difference == 0)
    }

    // T4: 같은 날 같은 금액 6건 + 환불 2건 → 4건 남고, 같은 실거래일이 우선.
    @Test func refundPrefersSameTradeDay() {
        var specs: [(String, String, Decimal, Decimal, String)] = (1...6).map {
            ("2026-10-28", "MOCA NGAY 28/10/2026", 33_000, 0, "FT\($0)")
        }
        specs.insert(("2026-10-27", "MOCA NGAY 27/10/2026", 33_000, 0, "FT0"), at: 0)
        specs += [("2026-10-29", "HOAN TRA NGAY 27/10/2026", 0, 33_000, "FT7"),
                  ("2026-10-29", "HOAN TRA NGAY 28/10/2026", 0, 33_000, "FT8")]
        let r = RefundOffsetter.offset(statement(1_000_000, specs))
        #expect(r.expenses.count == 5)
        #expect(!r.expenses.contains { $0.row.reference == "FT0" })  // 27일 결제가 27일 환불과 짝
        #expect(r.difference == 0)
    }

    @Test func sameReferenceCancel() {
        let s = statement(100_000, [
            ("2026-11-01", "SHOPEE", 50_000, 0, "FT99"),
            ("2026-11-05", "TRA SOAT CREDIT", 0, 50_000, "FT99\\TTT"),
        ])
        let r = RefundOffsetter.offset(s)
        #expect(r.lines.isEmpty)
        #expect(r.pairs.first?.rule == .sameReference)
        #expect(r.cleanClosing == 100_000 && r.difference == 0)
    }

    @Test func unmatchedRefundIsReported() {
        let r = RefundOffsetter.offset(statement(0, [("2026-11-16", "HOAN TRA", 0, 379_332, "FT1")]))
        #expect(r.unmatchedRefunds.count == 1)
        #expect(r.difference == 0)
    }

    @Test func cleanBalanceColumn() {
        let r = RefundOffsetter.offset(statement(1_000, [
            ("2026-11-01", "A", 100, 0, "1"), ("2026-11-01", "B", 300, 0, "2"),
            ("2026-11-01", "HOAN TRA", 0, 300, "3"), ("2026-11-02", "C", 0, 50, "4"),
        ]))
        #expect(r.lines.map(\.cleanBalance) == [900, 950])
    }

    // T11: 기초잔액 + 첫 입금 ≠ 첫 행 잔액 → 잔액 체인 오류.
    @Test func chainBreakDetected() {
        let s = BankStatement(fileName: "9월", opening: 6_657_548, rows: [
            StatementRow(id: 0, postedDay: d("2026-09-03"), detail: "transfer", deposit: 293_227, balance: 5_838_075),
            StatementRow(id: 1, postedDay: d("2026-09-04"), detail: "KFC", withdrawal: 38_075, balance: 5_800_000),
        ])
        let breaks = StatementValidator.chainBreaks(s)
        #expect(breaks.count == 1)
        #expect(breaks[0].gap == -1_112_700)
    }

    // T12: 기간은 이어지는데 잔액이 점프 → 명세서 결손. 기간이 비면 파일 미보유.
    @Test func gapKinds() {
        let sep = statement(1_000_000, [("2026-09-29", "x", 10_000, 0, "a")], fileName: "SaoKeTK_01092026_30092026")
        let oct = statement(231_000, [("2026-10-01", "y", 1_000, 0, "b")], fileName: "SaoKeTK_01102026_31102026")
        let dec = statement(oct.closing - 5, [("2026-12-02", "z", 1_000, 0, "c")], fileName: "SaoKeTK_01122026_31122026")
        let gaps = StatementValidator.gaps([dec, sep, oct])
        #expect(gaps.map(\.kind) == [.statementDefect, .missingFile])
        #expect(gaps[0].jump == -759_000)
    }

    // T15: 같은 파일명의 다른 기간이 와도 거래번호로 판단한다.
    @Test func duplicateByReference() {
        let s = statement(0, [("2026-11-25", "a", 1, 0, "FT1"), ("2026-11-26", "b", 1, 0, "FT2")],
                          fileName: "SaoKeTK_24112026_30112026")
        #expect(StatementValidator.duplicates(s, known: ["FT1", "FT2", "FT3"]).isFullDuplicate)
        #expect(StatementValidator.duplicates(s, known: ["FT1"]).newCount == 1)
        #expect(BankStatement.merged([s, s])?.rows.count == 2)
    }

    // T8: 은행 1건 476,400 = 가계부 8줄.
    @Test func subsetSumMatchesEightLines() {
        let bank = [StatementRow(id: 0, postedDay: d("2026-11-15"), tradeDay: d("2026-11-14"),
                                 detail: "VNPAY*WINCOMMERCE", withdrawal: 476_400)]
        let amounts: [Decimal] = [187_700, 81_000, 69_000, 45_900, 42_000, 20_000, 15_900, 14_900]
        var ledger = amounts.map { LedgerEntry(day: d("2026-11-14"), amount: $0, content: "품목") }
        ledger.append(LedgerEntry(day: d("2026-11-14"), amount: 33_000, content: "다른 것"))
        let r = LedgerReconciler.reconcile(expenses: bank, ledger: ledger, minorUnits: 0)
        #expect(r.matches.count == 1)
        #expect(r.matches[0].method == .subsetSum)
        #expect(r.matches[0].entries.count == 8)
        #expect(r.ledgerOnly.map(\.entry.amount) == [33_000])
    }

    @Test func oneToOneAscendingAndClassification() {
        let bank = [
            StatementRow(id: 0, postedDay: d("2026-11-10"), detail: "K MARKET", withdrawal: 50_000),
            StatementRow(id: 1, postedDay: d("2026-11-11"), detail: "K MARKET", withdrawal: 50_000),
            StatementRow(id: 2, postedDay: d("2026-11-12"), detail: "MPGS BEGROUP", withdrawal: 70_000),
            StatementRow(id: 3, postedDay: d("2026-11-13"), detail: "LOTTE MALL", withdrawal: 61_000),
        ]
        let ledger = [
            LedgerEntry(day: d("2026-11-10"), amount: 50_000, content: "마트"),
            LedgerEntry(day: d("2026-11-11"), amount: 50_000, content: "마트"),
            LedgerEntry(day: d("2026-11-13"), amount: 59_000, content: "오기입"),
            LedgerEntry(day: d("2026-12-02"), amount: 9_000, content: "다음 달"),
        ]
        let r = LedgerReconciler.reconcile(expenses: bank, ledger: ledger, minorUnits: 0)
        #expect(r.matches.count == 2)
        #expect(Set(r.bankOnly.map(\.kind)) == [.companyExpenseCandidate, .missingInLedger])
        let suspicious = r.ledgerOnly.first { $0.kind == .suspicious }
        #expect(suspicious?.entry.amount == 59_000)
        #expect(suspicious?.similarBank.first?.withdrawal == 61_000)
        #expect(r.ledgerOnly.contains { $0.kind == .outOfRange && $0.entry.amount == 9_000 })
    }

    @Test func techcombankParser() throws {
        func row(_ cells: [Int: String]) -> [String] {
            var r = Array(repeating: "", count: 44)
            for (k, v) in cells { r[k - 1] = v }
            return r
        }
        var table = Array(repeating: [String](), count: 5)
        table.append(["", "Số dư đầu kỳ / Opening balance", "", "1,000,000"])
        table += Array(repeating: [String](), count: 26)
        table.append(row([2: "13/11/2026", 7: "MOCA", 18: "MOCA.,CORP NGAY 12/11/2026", 22: "FT123",
                          32: "61,000", 38: "None", 43: "939,000"]))
        table.append(row([2: "14/11/2026", 18: "Tra lai so du", 22: "FT124", 38: "247", 43: "939,247"]))
        #expect(TechcombankStatementParser.looksLike(table))
        let s = try TechcombankStatementParser.parse(table: table, fileName: "SaoKeTK_01112026_30112026.xlsx")
        #expect(s.opening == 1_000_000)
        #expect(s.rows.count == 2)
        #expect(s.rows[0].tradeDay == d("2026-11-12") && s.rows[0].withdrawal == 61_000)
        #expect(s.rows[1].deposit == 247)
        #expect(s.closing == 939_247)
        #expect(StatementValidator.chainBreaks(s).isEmpty)
        #expect(s.declaredPeriod == d("2026-11-01")...d("2026-11-30"))
    }

    @Test func merchantRules() {
        let grab = StatementRow(id: 0, postedDay: d("2026-11-01"), detail: "MOCA.,CORP TID 31000010", withdrawal: 1)
        let refund = StatementRow(id: 1, postedDay: d("2026-11-01"), detail: "MOCA.,CORP TID 31000002", withdrawal: 1)
        #expect(MerchantRule.match(grab, in: MerchantRule.defaults)?.isCompanyExpenseCandidate == true)
        #expect(MerchantRule.match(refund, in: MerchantRule.defaults)?.category == "MOCA 환불 전표")
    }
}
