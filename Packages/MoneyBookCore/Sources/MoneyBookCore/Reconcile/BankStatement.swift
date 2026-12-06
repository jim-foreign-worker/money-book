import Foundation

/// 은행 명세서 한 행. 금액은 모두 양수(출금·입금 중 하나만 0이 아님).
public struct StatementRow: Hashable, Sendable, Identifiable {
    /// 명세서 안의 순번(0부터, 시간 순).
    public var id: Int
    /// 기표일(은행 처리일, 실제 거래 다음 영업일일 수 있음).
    public var postedDay: LocalDay
    /// 상세내용의 'NGAY dd/mm/yyyy'(실거래일). 없으면 nil.
    public var tradeDay: LocalDay?
    public var counterparty: String
    public var detail: String
    /// 거래번호(FT…, 정산 입금은 \BNK, 매입취소는 \TTT 접미).
    public var reference: String
    public var withdrawal: Decimal
    public var deposit: Decimal
    /// 은행이 찍은 행 잔액.
    public var balance: Decimal?

    public init(id: Int, postedDay: LocalDay, tradeDay: LocalDay? = nil, counterparty: String = "", detail: String,
                reference: String = "", withdrawal: Decimal = 0, deposit: Decimal = 0, balance: Decimal? = nil) {
        self.id = id
        self.postedDay = postedDay
        self.tradeDay = tradeDay ?? StatementRow.tradeDay(in: detail)
        self.counterparty = counterparty
        self.detail = detail
        self.reference = reference
        self.withdrawal = withdrawal
        self.deposit = deposit
        self.balance = balance
    }

    /// 대조에 쓰는 날짜: 실거래일이 있으면 그 날, 없으면 기표일.
    public var day: LocalDay { tradeDay ?? postedDay }
    public var amount: Decimal { deposit - withdrawal }
    public var isWithdrawal: Bool { withdrawal > 0 }
    /// '\BNK', '\TTT' 같은 접미를 뗀 거래번호.
    public var baseReference: String {
        String(reference.split(separator: "\\", maxSplits: 1).first ?? "").trimmingCharacters(in: .whitespaces)
    }

    static func tradeDay(in detail: String) -> LocalDay? {
        guard let m = detail.uppercased().firstMatch(of: /NGAY\s*(\d{1,2})\/(\d{1,2})\/(\d{4})/) else { return nil }
        return LocalDay(year: Int(m.3)!, month: Int(m.2)!, day: Int(m.1)!)
    }
}

public struct BankStatement: Sendable {
    public var fileName: String
    public var opening: Decimal
    public var rows: [StatementRow]
    /// 파일이 주장하는 기간(파일명·머리말). 실제 행 날짜와 다를 수 있다(V3 사례).
    public var declaredPeriod: ClosedRange<LocalDay>?

    public init(fileName: String = "", opening: Decimal, rows: [StatementRow], declaredPeriod: ClosedRange<LocalDay>? = nil) {
        self.fileName = fileName
        self.opening = opening
        self.rows = rows
        self.declaredPeriod = declaredPeriod
    }

    public var totalDeposit: Decimal { rows.reduce(0) { $0 + $1.deposit } }
    public var totalWithdrawal: Decimal { rows.reduce(0) { $0 + $1.withdrawal } }
    /// 기말잔액: 마지막 행의 은행 잔액, 없으면 계산값.
    public var closing: Decimal { rows.last?.balance ?? (opening + totalDeposit - totalWithdrawal) }
    public var firstDay: LocalDay? { rows.map(\.postedDay).min() }
    public var lastDay: LocalDay? { rows.map(\.postedDay).max() }
}

public enum StatementParseError: Error, Equatable, LocalizedError {
    case noTransactions
    case noOpeningBalance

    public var errorDescription: String? {
        switch self {
        case .noTransactions: "명세서에서 거래 행을 찾지 못했습니다."
        case .noOpeningBalance: "명세서에서 기초잔액(Opening balance)을 찾지 못했습니다."
        }
    }
}

/// Techcombank 'SaoKeTK_*.xlsx' 첫 시트. 열 위치는 1부터 센 2·7·12·18·22·32·38·43열로 고정이다.
/// 거래는 보통 33행부터지만, 행 번호에 기대지 않고 2열이 dd/mm/yyyy인 행을 거래로 읽는다.
public enum TechcombankStatementParser {
    static let columns = (posted: 1, counterparty: 6, bank: 11, detail: 17, reference: 21,
                          withdrawal: 31, deposit: 37, balance: 42)

    public static func looksLike(_ table: [[String]]) -> Bool {
        table.prefix(40).contains { row in row.contains { $0.contains("Opening balance") || $0.contains("Số dư đầu kỳ") } }
    }

    public static func parse(table: [[String]], fileName: String = "") throws -> BankStatement {
        guard let opening = openingBalance(table) else { throw StatementParseError.noOpeningBalance }
        var rows: [StatementRow] = []
        for line in table {
            func cell(_ i: Int) -> String { line.indices.contains(i) ? line[i].trimmingCharacters(in: .whitespacesAndNewlines) : "" }
            guard let posted = ddmmyyyy(cell(columns.posted)) else { continue }
            let withdrawal = amount(cell(columns.withdrawal))
            let deposit = amount(cell(columns.deposit))
            guard withdrawal != 0 || deposit != 0 else { continue }
            rows.append(StatementRow(
                id: rows.count, postedDay: posted, counterparty: cell(columns.counterparty), detail: cell(columns.detail),
                reference: cell(columns.reference), withdrawal: withdrawal, deposit: deposit,
                balance: DecimalText.parseAmount(cell(columns.balance))
            ))
        }
        guard !rows.isEmpty else { throw StatementParseError.noTransactions }
        return BankStatement(fileName: fileName, opening: opening, rows: rows, declaredPeriod: declaredPeriod(fileName: fileName))
    }

    /// 'Số dư đầu kỳ / Opening balance' 라벨 행에서 라벨 뒤 첫 숫자.
    static func openingBalance(_ table: [[String]]) -> Decimal? {
        for row in table {
            guard let labelIndex = row.firstIndex(where: { $0.contains("Opening balance") || $0.contains("Số dư đầu kỳ") }) else { continue }
            for cell in row[(labelIndex + 1)...] {
                if let value = DecimalText.parseAmount(cell) { return value }
            }
        }
        return nil
    }

    /// 'SaoKeTK_24112026_30112026' → 2026-11-24...2026-11-30 (파일이 주장하는 기간일 뿐이다).
    public static func declaredPeriod(fileName: String) -> ClosedRange<LocalDay>? {
        guard let m = fileName.firstMatch(of: /(\d{2})(\d{2})(\d{4})_(\d{2})(\d{2})(\d{4})/),
              let a = LocalDay(year: Int(m.3)!, month: Int(m.2)!, day: Int(m.1)!),
              let b = LocalDay(year: Int(m.6)!, month: Int(m.5)!, day: Int(m.4)!), a <= b else { return nil }
        return a...b
    }

    static func ddmmyyyy(_ text: String) -> LocalDay? {
        guard let m = text.wholeMatch(of: /(\d{1,2})\/(\d{1,2})\/(\d{4})(\s.*)?/) else { return nil }
        return LocalDay(year: Int(m.3)!, month: Int(m.2)!, day: Int(m.1)!)
    }

    static func amount(_ text: String) -> Decimal {
        guard !text.isEmpty, text.lowercased() != "none" else { return 0 }
        return abs(DecimalText.parseAmount(text) ?? 0)
    }
}
