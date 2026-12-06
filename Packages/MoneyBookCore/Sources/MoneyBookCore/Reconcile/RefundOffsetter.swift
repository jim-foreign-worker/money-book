import Foundation

/// 상계 후 남는 한 줄. 은행 원본 행 그대로이거나(부분환불은) 순액으로 바꾼 줄.
public struct CleanLine: Hashable, Sendable, Identifiable {
    public var id: Int { row.id }
    public var row: StatementRow
    /// 부분환불로 순액이 됐으면 원래 결제·환불 행 번호.
    public var mergedRowIDs: [Int]
    /// 정리 잔액(INV4): 기초잔액에서 시작해 남은 줄만으로 다시 계산한 잔액.
    public var cleanBalance: Decimal = 0
}

/// 지운 짝과 근거. 사용자는 「왜 사라졌지」를 가장 많이 묻는다.
public struct OffsetPair: Hashable, Sendable {
    public enum Rule: String, Hashable, Sendable {
        /// R1 부분 환불 합산.
        case partialRefund = "R1"
        /// R2 거래번호 동일 쌍.
        case sameReference = "R2"
        /// R3 환불 입금 ↔ 직전 같은 금액 출금.
        case refund = "R3"
    }

    public var rule: Rule
    public var payment: StatementRow
    public var refund: StatementRow
    /// 부분환불의 남은 순 지출.
    public var net: Decimal?

    public var reason: String {
        switch rule {
        case .partialRefund: "결제 직후 같은 날 부분 환불 → 순액으로 합침"
        case .sameReference: "거래번호가 같은 결제·취소 쌍"
        case .refund: payment.tradeDay != nil && payment.tradeDay == refund.tradeDay
            ? "환불 입금 ↔ 같은 실거래일·같은 금액 결제" : "환불 입금 ↔ 직전 같은 금액 결제"
        }
    }
}

public struct OffsetResult: Sendable {
    public var opening: Decimal
    public var lines: [CleanLine]
    public var pairs: [OffsetPair]
    /// 원 결제를 못 찾은 환불(경고).
    public var unmatchedRefunds: [StatementRow]
    /// 은행이 찍은 기말잔액.
    public var bankClosing: Decimal

    public var totalDeposit: Decimal { lines.reduce(0) { $0 + $1.row.deposit } }
    public var totalWithdrawal: Decimal { lines.reduce(0) { $0 + $1.row.withdrawal } }
    public var cleanClosing: Decimal { opening + totalDeposit - totalWithdrawal }
    /// INV1: 반드시 0이어야 한다.
    public var difference: Decimal { cleanClosing - bankClosing }
    public var remainingDeposits: [CleanLine] { lines.filter { $0.row.deposit > 0 } }
    public var expenses: [CleanLine] { lines.filter { $0.row.withdrawal > 0 } }
}

/// R1 → R2 → R3 순서로 결제·환불을 상계한다. 정밀한 규칙이 먼저 돌아야 같은 금액 후보를 엉뚱하게 뺏지 않는다.
/// 모든 제거는 같은 금액의 짝과 함께 일어나므로(INV2) 정리 후 잔액은 은행 기말잔액과 같다.
public enum RefundOffsetter {
    /// 환불 입금으로 보는 상세내용 머리말.
    public static let refundPrefixes = ["HOAN TRA", "TRA SOAT"]

    public static func isRefund(_ row: StatementRow) -> Bool {
        guard row.deposit > 0 else { return false }
        let detail = row.detail.uppercased().folding(options: .diacriticInsensitive, locale: nil)
        return refundPrefixes.contains { detail.hasPrefix($0) || detail.contains(" \($0)") }
            || (detail.contains("TRA SOAT") && (detail.contains("CREDIT") || detail.contains("REV")))
    }

    public static func offset(_ statement: BankStatement) -> OffsetResult {
        let rows = statement.rows
        var removed = Set<Int>()
        var replaced: [Int: CleanLine] = [:]
        var pairs: [OffsetPair] = []

        // R1 부분 환불: 결제 바로 다음 행이 같은 날 더 작은 환불.
        for (payment, refund) in zip(rows, rows.dropFirst())
        where payment.withdrawal > 0 && isRefund(refund) && refund.postedDay == payment.postedDay
            && refund.deposit < payment.withdrawal && !removed.contains(payment.id) {
            let net = payment.withdrawal - refund.deposit
            var netRow = payment
            netRow.withdrawal = net
            replaced[payment.id] = CleanLine(row: netRow, mergedRowIDs: [payment.id, refund.id])
            removed.insert(refund.id)
            pairs.append(OffsetPair(rule: .partialRefund, payment: payment, refund: refund, net: net))
        }
        let consumed = { (row: StatementRow) in removed.contains(row.id) || replaced[row.id] != nil }

        // R2 거래번호가 정확히 2행이고 같은 금액의 출금·입금.
        let byReference = Dictionary(grouping: rows.filter { !$0.baseReference.isEmpty }, by: \.baseReference)
        for group in byReference.values.sorted(by: { $0[0].id < $1[0].id }) where group.count == 2 {
            let (a, b) = (group[0], group[1])
            guard !consumed(a), !consumed(b) else { continue }
            let pair: (StatementRow, StatementRow)? =
                a.withdrawal > 0 && b.deposit == a.withdrawal ? (a, b)
                : b.withdrawal > 0 && a.deposit == b.withdrawal ? (b, a) : nil
            guard let (payment, refund) = pair else { continue }
            removed.formUnion([payment.id, refund.id])
            pairs.append(OffsetPair(rule: .sameReference, payment: payment, refund: refund))
        }

        // R3 환불 입금 ↔ 그 이전의 같은 금액 출금. 실거래일이 같은 것 우선, 그다음 가장 가까운 직전.
        var unmatched: [StatementRow] = []
        for refund in rows where isRefund(refund) && !consumed(refund) {
            let candidates = rows.filter { $0.id < refund.id && $0.withdrawal == refund.deposit && !consumed($0) }
            let sameDay = candidates.last { refund.tradeDay != nil && $0.tradeDay == refund.tradeDay }
            guard let payment = sameDay ?? candidates.last else { unmatched.append(refund); continue }
            removed.formUnion([payment.id, refund.id])
            pairs.append(OffsetPair(rule: .refund, payment: payment, refund: refund))
        }

        var lines: [CleanLine] = []
        var balance = statement.opening
        for row in rows where !removed.contains(row.id) {
            var line = replaced[row.id] ?? CleanLine(row: row, mergedRowIDs: [])
            balance += line.row.deposit - line.row.withdrawal
            line.cleanBalance = balance
            lines.append(line)
        }
        return OffsetResult(opening: statement.opening, lines: lines, pairs: pairs.sorted { $0.payment.id < $1.payment.id },
                            unmatchedRefunds: unmatched, bankClosing: statement.closing)
    }
}

extension BankStatement {
    /// 여러 명세서를 기간 순으로 잇고, 거래번호가 같은 행(중복 파일)은 한 번만 넣는다.
    public static func merged(_ statements: [BankStatement]) -> BankStatement? {
        let sorted = statements.filter { $0.firstDay != nil }.sorted { $0.firstDay! < $1.firstDay! }
        guard let first = sorted.first else { return nil }
        var seen = Set<String>()
        var rows: [StatementRow] = []
        for statement in sorted {
            for row in statement.rows where seen.insert(StatementValidator.rowKey(row)).inserted {
                var copy = row
                copy.id = rows.count
                rows.append(copy)
            }
        }
        return BankStatement(fileName: sorted.map(\.fileName).joined(separator: ", "), opening: first.opening, rows: rows)
    }
}
