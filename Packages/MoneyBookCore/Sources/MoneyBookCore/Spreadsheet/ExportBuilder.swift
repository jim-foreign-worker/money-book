import Foundation

/// 내보낼 거래 한 건(이름까지 풀어 놓은 값).
public struct ExportRow: Sendable {
    public var record: TransactionRecord
    public var accountName: String
    public var counterAccountName: String?
    public var counterCurrency: CurrencyCode?
    public var memo: String
    public var tags: [String]

    public init(record: TransactionRecord, accountName: String, counterAccountName: String? = nil,
                counterCurrency: CurrencyCode? = nil, memo: String = "", tags: [String] = []) {
        self.record = record
        self.accountName = accountName
        self.counterAccountName = counterAccountName
        self.counterCurrency = counterCurrency
        self.memo = memo
        self.tags = tags
    }
}

/// 엑셀 다운로드(F14). 앞 12열은 업로드 템플릿과 같아서 내려받은 파일을 그대로 다시 올릴 수 있다.
/// 뒤에 환산 열(기준 통화, 환산 금액, 적용 환율, 환율 기준일)을 붙인다.
public enum ExportBuilder {
    public static let conversionHeaders = ["기준 통화", "환산 금액", "적용 환율", "환율 기준일"]

    public static var header: [String] { ImportField.templateFields.map(\.title) + conversionHeaders }

    public static func table(rows: [ExportRow], baseCurrency: CurrencyCode, rates: ExchangeRateTable) -> [[SheetCell]] {
        let sorted = rows.sorted { ($0.record.day, $0.record.id.uuidString) < ($1.record.day, $1.record.id.uuidString) }
        var table: [[SheetCell]] = [header.map(SheetCell.text)]
        for row in sorted {
            let r = row.record
            let converted = rates.convert(Money(r.amount, r.currency), to: baseCurrency, on: r.day)
            let isCrossTransfer = r.kind == .transfer && row.counterCurrency != nil && row.counterCurrency != r.currency
            table.append([
                .text(r.day.iso),
                .text(r.kind.title),
                .number(r.amount),
                .text(r.currency.rawValue),
                text(row.accountName),
                text(row.counterAccountName ?? ""),
                isCrossTransfer ? (r.incomingAmount.map(SheetCell.number) ?? .empty) : .empty,
                text(r.categoryName ?? ""),
                text(r.subcategoryName ?? ""),
                text(r.content),
                text(row.memo),
                text(row.tags.joined(separator: ",")),
                .text(baseCurrency.rawValue),
                converted.map { .number($0.converted.roundedForDisplay) } ?? .text("환율 없음"),
                converted.map { .number($0.applied.rate.rounded(scale: 8)) } ?? .empty,
                converted.flatMap { $0.applied.publishedDay }.map { .text($0.iso) } ?? .empty,
            ])
        }
        return table
    }

    public static func csv(rows: [ExportRow], baseCurrency: CurrencyCode, rates: ExchangeRateTable) -> Data {
        CSV.encode(table(rows: rows, baseCurrency: baseCurrency, rates: rates).map { $0.map(\.plainText) })
    }

    public static func xlsx(rows: [ExportRow], baseCurrency: CurrencyCode, rates: ExchangeRateTable) -> Data {
        XLSXWriter.write([SheetData(name: "거래", rows: table(rows: rows, baseCurrency: baseCurrency, rates: rates))])
    }

    /// 빈 업로드 템플릿(머리글 + 예시 3행).
    public static func templateXLSX() -> Data {
        let header = ImportField.templateFields.map { SheetCell.text($0.title) }
        let examples: [[SheetCell]] = [
            [.text("2025-01-05"), .text("지출"), .number(12_000), .text("KRW"), .text("신용카드"), .empty, .empty,
             .text("식비"), .text("점심"), .text("김밥집"), .empty, .text("회사")],
            [.text("2025-01-06"), .text("수입"), .number(3_000_000), .text("KRW"), .text("월급통장"), .empty, .empty,
             .text("급여"), .empty, .text("1월 급여"), .empty, .empty],
            [.text("2025-01-07"), .text("이체"), .number(500_000), .text("KRW"), .text("월급통장"), .text("달러 통장"),
             .number(340), .empty, .empty, .text("환전"), .empty, .empty],
        ]
        return XLSXWriter.write([SheetData(name: "거래", rows: [header] + examples)])
    }

    private static func text(_ value: String) -> SheetCell {
        value.isEmpty ? .empty : .text(CSV.neutralizeFormula(value))
    }
}
