import Foundation

/// 업로드 항목(F23).
public enum ImportField: String, CaseIterable, Codable, Sendable {
    case date, kind, amount, currency, account, counterAccount, incomingAmount
    case category, subcategory, content, memo, tags
    /// 은행 내역처럼 출금·입금이 열로 나뉜 경우. 금액 열 대신 쓴다(템플릿에는 없다).
    case withdrawal, deposit

    /// 열 매핑 화면에 보여 줄 순서(출금·입금은 금액 옆).
    public static let mappingOrder: [ImportField] = [
        .date, .kind, .amount, .withdrawal, .deposit, .currency, .account, .counterAccount, .incomingAmount,
        .category, .subcategory, .content, .memo, .tags,
    ]

    /// 업로드 템플릿·다운로드 파일의 열(순서가 곧 열 순서).
    public static let templateFields: [ImportField] = [
        .date, .kind, .amount, .currency, .account, .counterAccount, .incomingAmount,
        .category, .subcategory, .content, .memo, .tags,
    ]

    /// 템플릿 머리글.
    public var title: String {
        switch self {
        case .date: "날짜"
        case .kind: "구분"
        case .amount: "금액"
        case .currency: "통화"
        case .account: "계좌"
        case .counterAccount: "상대 계좌"
        case .incomingAmount: "상대 계좌 입금액"
        case .category: "대분류"
        case .subcategory: "소분류"
        case .content: "내용(가맹점)"
        case .memo: "메모"
        case .tags: "태그"
        case .withdrawal: "출금"
        case .deposit: "입금"
        }
    }

    /// 다른 앱·은행 내역의 머리글도 알아보기 위한 별칭.
    var aliases: [String] {
        switch self {
        case .date: ["날짜", "일자", "거래일", "거래일자", "거래일시", "일시", "date"]
        case .kind: ["구분", "유형", "수입/지출", "타입", "type", "kind"]
        case .amount: ["금액", "거래금액", "amount"]
        case .currency: ["통화", "화폐", "currency"]
        case .account: ["계좌", "자산", "출금계좌", "결제수단", "account", "asset"]
        case .counterAccount: ["상대 계좌", "상대계좌", "입금계좌", "받는계좌", "to account", "counter account"]
        case .incomingAmount: ["상대 계좌 입금액", "받은금액", "incoming amount"]
        case .category: ["대분류", "분류", "카테고리", "category"]
        case .subcategory: ["소분류", "subcategory"]
        case .content: ["내용(가맹점)", "내용", "가맹점", "적요", "거래처", "description", "payee", "merchant"]
        case .memo: ["메모", "비고", "memo", "note"]
        case .tags: ["태그", "tag", "tags"]
        case .withdrawal: ["출금", "출금액", "출금금액", "찾으신금액", "지급", "지급액", "withdrawal", "debit"]
        case .deposit: ["입금", "입금액", "입금금액", "맡기신금액", "deposit", "credit"]
        }
    }
}

/// 열 번호(0부터) ↔ 항목. 사용자가 미리보기 화면에서 고칠 수 있다.
public struct ColumnMapping: Codable, Equatable, Sendable {
    public var columns: [ImportField: Int]

    public init(columns: [ImportField: Int] = [:]) {
        self.columns = columns
    }

    public static func detect(header: [String]) -> ColumnMapping {
        var mapping = ColumnMapping()
        let normalizedHeader = header.map(normalize)
        for field in ImportField.allCases {
            let aliases = Set(field.aliases.map(normalize))
            if let index = normalizedHeader.firstIndex(where: { aliases.contains($0) }),
               !mapping.columns.values.contains(index) {
                mapping.columns[field] = index
            }
        }
        // 출금·입금 열이 둘 다 있으면 나뉜 형식으로 본다. 하나만 잡혔으면 오인식일 수 있어 버린다.
        if mapping.columns[.withdrawal] != nil && mapping.columns[.deposit] != nil {
            mapping.columns[.amount] = nil
        } else {
            mapping.columns[.withdrawal] = nil
            mapping.columns[.deposit] = nil
        }
        return mapping
    }

    /// 필수 항목. 금액은 '금액 열' 또는 '출금·입금 열 중 하나 이상'이면 된다.
    public static let requiredFields: [ImportField] = [.date, .amount, .account]

    /// 금액을 출금·입금 열로 읽는지.
    public var usesSplitAmount: Bool {
        columns[.amount] == nil && (columns[.withdrawal] != nil || columns[.deposit] != nil)
    }

    public var missingRequired: [ImportField] {
        Self.requiredFields.filter { field in
            field == .amount ? columns[.amount] == nil && !usesSplitAmount : columns[field] == nil
        }
    }

    /// 항목에 열을 지정한다. 한 열은 한 항목에만 쓰므로, 그 열을 쓰던 다른 항목은 해제한다.
    public mutating func assign(_ field: ImportField, to column: Int?) {
        guard let column else {
            columns[field] = nil
            return
        }
        for (other, index) in columns where index == column && other != field {
            columns[other] = nil
        }
        // 금액 열과 출금·입금 열은 함께 쓰지 않는다.
        switch field {
        case .amount:
            columns[.withdrawal] = nil
            columns[.deposit] = nil
        case .withdrawal, .deposit:
            columns[.amount] = nil
        default:
            break
        }
        columns[field] = column
    }

    public func field(forColumn column: Int) -> ImportField? {
        columns.first { $0.value == column }?.key
    }

    static func normalize(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }
}

public enum ImportIssue: Hashable, Sendable {
    case invalidDate(String)
    case invalidAmount(String)
    /// 한 행에 출금과 입금이 모두 적혀 있다.
    case bothWithdrawalAndDeposit
    case unknownKind(String)
    case missingAccount
    case invalidCurrency(String)
    case currencyMismatch(account: String, accountCurrency: CurrencyCode, cell: CurrencyCode)
    case missingCounterAccount
    case sameAccountTransfer
    case missingIncomingAmount
    /// 경고: 같은 거래가 이미 있다.
    case duplicate
    /// 경고: 없는 계좌라 새로 만든다.
    case newAccount(String)

    public var isBlocking: Bool {
        switch self {
        case .duplicate, .newAccount: false
        default: true
        }
    }

    public var message: String {
        switch self {
        case .invalidDate(let s): "날짜를 읽을 수 없습니다: \(s.isEmpty ? "(빈칸)" : s)"
        case .invalidAmount(let s): "금액을 읽을 수 없습니다: \(s.isEmpty ? "(빈칸)" : s)"
        case .bothWithdrawalAndDeposit: "출금과 입금이 한 행에 모두 있습니다"
        case .unknownKind(let s): "구분은 수입·지출·이체 중 하나여야 합니다: \(s)"
        case .missingAccount: "계좌가 비어 있습니다"
        case .invalidCurrency(let s): "통화 코드를 읽을 수 없습니다: \(s)"
        case let .currencyMismatch(account, accountCurrency, cell):
            "'\(account)' 계좌는 \(accountCurrency) 계좌인데 통화가 \(cell)로 적혀 있습니다"
        case .missingCounterAccount: "이체는 상대 계좌가 필요합니다"
        case .sameAccountTransfer: "같은 계좌로는 이체할 수 없습니다"
        case .missingIncomingAmount: "통화가 다른 계좌로 이체할 때는 입금액이 필요합니다"
        case .duplicate: "이미 같은 거래가 있습니다"
        case .newAccount(let name): "'\(name)' 계좌를 새로 만듭니다"
        }
    }
}

public struct ImportedRow: Identifiable, Sendable {
    /// 파일에서의 행 번호(1부터, 엑셀과 같게).
    public let id: Int
    public var day: LocalDay?
    public var kind: TransactionKind?
    public var amount: Decimal?
    public var currency: CurrencyCode?
    public var account: String
    public var counterAccount: String?
    public var incomingAmount: Decimal?
    public var category: String
    public var subcategory: String
    public var content: String
    public var memo: String
    public var tags: [String]
    public var issues: [ImportIssue]

    public var hasBlockingIssue: Bool { issues.contains(where: \.isBlocking) }
    public var isDuplicate: Bool { issues.contains(.duplicate) }

    public var fingerprint: String? {
        guard let day, let kind, let amount, let currency else { return nil }
        return ImportFingerprint.make(day: day, kind: kind, amount: amount, currency: currency,
                                      account: account, content: content)
    }
}

/// 중복 판별 키: 날짜·구분·금액·통화·계좌·내용이 모두 같으면 같은 거래로 본다.
public enum ImportFingerprint {
    public static func make(day: LocalDay, kind: TransactionKind, amount: Decimal, currency: CurrencyCode,
                            account: String, content: String) -> String {
        [day.iso, kind.rawValue, DecimalText.encode(amount), currency.rawValue,
         ImportContext.normalizeName(account), ImportContext.normalizeName(content)].joined(separator: "|")
    }
}

public struct ImportContext: Sendable {
    public enum AmbiguousDateOrder: Sendable { case dayFirst, monthFirst }

    public var baseCurrency: CurrencyCode
    /// 이미 있는 계좌: 정규화한 이름 → 통화.
    public var accounts: [String: CurrencyCode]
    public var existingFingerprints: Set<String>
    /// "03/04/2024"처럼 연도가 뒤에 오는 날짜를 읽는 순서.
    public var ambiguousDateOrder: AmbiguousDateOrder

    public init(baseCurrency: CurrencyCode, accounts: [String: CurrencyCode] = [:],
                existingFingerprints: Set<String> = [], ambiguousDateOrder: AmbiguousDateOrder = .dayFirst) {
        self.baseCurrency = baseCurrency
        self.accounts = Dictionary(accounts.map { (Self.normalizeName($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        self.existingFingerprints = existingFingerprints
        self.ambiguousDateOrder = ambiguousDateOrder
    }

    public static func normalizeName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public struct NewAccount: Hashable, Sendable {
    public let name: String
    public let currency: CurrencyCode
}

public struct ImportPreview: Sendable {
    public let mapping: ColumnMapping
    public let rows: [ImportedRow]
    public let newAccounts: [NewAccount]

    public var importable: [ImportedRow] { rows.filter { !$0.hasBlockingIssue } }
    public var errorCount: Int { rows.filter(\.hasBlockingIssue).count }
    public var duplicateCount: Int { rows.filter { $0.isDuplicate && !$0.hasBlockingIssue }.count }
}

/// 표(CSV·XLSX에서 읽은 문자열 2차원 배열)를 거래 후보로 바꾸고 검증한다.
/// 저장은 하지 않는다. 미리보기에서 사용자가 확인한 뒤 앱이 저장한다.
public enum ImportParser {
    /// 머리글 행 찾기. 은행·카드사 내역은 위에 제목·조회 기간 같은 줄이 있는 경우가 많다.
    /// 앞쪽 maxScan행 중 알아본 항목이 가장 많은 행(필수 항목은 가중치 2배). 하나도 없으면 0.
    public static func detectHeaderRow(_ table: [[String]], maxScan: Int = 20) -> Int {
        var best = (row: 0, score: 0)
        for index in table.indices.prefix(maxScan) {
            let mapping = ColumnMapping.detect(header: table[index])
            let score = mapping.columns.keys.reduce(0) { $0 + (ColumnMapping.requiredFields.contains($1) ? 2 : 1) }
            if score > best.score { best = (index, score) }
        }
        return best.row
    }

    public static func preview(table: [[String]], headerRow: Int = 0, mapping: ColumnMapping? = nil,
                               context: ImportContext) -> ImportPreview {
        guard table.indices.contains(headerRow) else {
            return ImportPreview(mapping: mapping ?? ColumnMapping(), rows: [], newAccounts: [])
        }
        let mapping = mapping ?? ColumnMapping.detect(header: table[headerRow])
        var newAccounts: [String: NewAccount] = [:]
        var order: [String] = []
        var rows: [ImportedRow] = []

        for index in table.indices where index > headerRow {
            let cells = table[index]
            guard cells.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { continue }
            let row = parseRow(cells, rowNumber: index + 1, mapping: mapping, context: context,
                               newAccounts: &newAccounts, order: &order)
            rows.append(row)
        }
        return ImportPreview(mapping: mapping, rows: rows, newAccounts: order.compactMap { newAccounts[$0] })
    }

    private static func parseRow(
        _ cells: [String], rowNumber: Int, mapping: ColumnMapping, context: ImportContext,
        newAccounts: inout [String: NewAccount], order: inout [String]
    ) -> ImportedRow {
        func cell(_ field: ImportField) -> String {
            guard let i = mapping.columns[field], cells.indices.contains(i) else { return "" }
            return cells[i].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var issues: [ImportIssue] = []

        let dateText = cell(.date)
        let day = DateCellParser.parse(dateText, order: context.ambiguousDateOrder)
        if day == nil { issues.append(.invalidDate(dateText)) }

        // 금액은 부호 있는 값으로 읽는다(음수 = 출금). 출금·입금 열이면 출금은 음수, 입금은 양수로 바꾼다.
        var amount: Decimal?
        if mapping.usesSplitAmount {
            let withdrawalText = cell(.withdrawal)
            let depositText = cell(.deposit)
            let withdrawal = DecimalText.parseAmount(withdrawalText).flatMap { $0 == 0 ? nil : abs($0) }
            let deposit = DecimalText.parseAmount(depositText).flatMap { $0 == 0 ? nil : abs($0) }
            switch (withdrawal, deposit) {
            case let (w?, nil): amount = -w
            case let (nil, d?): amount = d
            case (_?, _?): issues.append(.bothWithdrawalAndDeposit)
            case (nil, nil):
                let unreadable = [withdrawalText, depositText].first { !$0.isEmpty && DecimalText.parseAmount($0) == nil }
                issues.append(.invalidAmount(unreadable ?? ""))
            }
        } else {
            let amountText = cell(.amount)
            amount = DecimalText.parseAmount(amountText)
            if amount == nil || amount == 0 { issues.append(.invalidAmount(amountText)) }
        }

        let kindText = cell(.kind)
        var kind: TransactionKind?
        if kindText.isEmpty {
            // 구분이 없으면 부호로 판단한다(은행 내역: 음수 = 출금).
            if let a = amount, a != 0 { kind = a < 0 ? .expense : .income }
        } else if let parsed = TransactionKind(cell: kindText) {
            kind = parsed
        } else {
            issues.append(.unknownKind(kindText))
        }
        if let a = amount { amount = abs(a) }

        var cellCurrency: CurrencyCode?
        let currencyText = cell(.currency)
        if !currencyText.isEmpty {
            cellCurrency = CurrencyCode(currencyText)
            if cellCurrency == nil { issues.append(.invalidCurrency(currencyText)) }
        }

        let account = cell(.account)
        var currency: CurrencyCode?
        if account.isEmpty {
            issues.append(.missingAccount)
        } else {
            currency = resolveAccount(account, cellCurrency: cellCurrency, context: context,
                                      newAccounts: &newAccounts, order: &order, issues: &issues)
        }

        var counterAccount: String?
        var incomingAmount: Decimal?
        if kind == .transfer {
            let counter = cell(.counterAccount)
            if counter.isEmpty {
                issues.append(.missingCounterAccount)
            } else if ImportContext.normalizeName(counter) == ImportContext.normalizeName(account) {
                issues.append(.sameAccountTransfer)
            } else {
                counterAccount = counter
                // 새 상대 계좌의 통화는 알 수 없으므로 출금 계좌 통화로 둔다.
                let counterCurrency = resolveAccount(counter, cellCurrency: nil, fallback: currency, context: context,
                                                     newAccounts: &newAccounts, order: &order, issues: &issues)
                if let currency, currency != counterCurrency {
                    incomingAmount = DecimalText.parseAmount(cell(.incomingAmount)).map { abs($0) }
                    if incomingAmount == nil || incomingAmount == 0 { issues.append(.missingIncomingAmount) }
                }
            }
        }

        var row = ImportedRow(
            id: rowNumber, day: day, kind: kind, amount: amount, currency: currency,
            account: account, counterAccount: counterAccount, incomingAmount: incomingAmount,
            category: kind == .transfer ? "" : cell(.category),
            subcategory: kind == .transfer ? "" : cell(.subcategory),
            content: cell(.content), memo: cell(.memo),
            tags: cell(.tags).split(whereSeparator: { $0 == "," || $0 == "#" || $0 == " " })
                .map { String($0) }.filter { !$0.isEmpty },
            issues: issues
        )
        if let fingerprint = row.fingerprint, context.existingFingerprints.contains(fingerprint) {
            row.issues.append(.duplicate)
        }
        return row
    }

    /// 계좌 통화를 정한다. 기존 계좌면 그 통화(엑셀 통화와 다르면 오류), 새 계좌면 엑셀 통화 → fallback → 기준 통화.
    private static func resolveAccount(
        _ name: String, cellCurrency: CurrencyCode?, fallback: CurrencyCode? = nil, context: ImportContext,
        newAccounts: inout [String: NewAccount], order: inout [String], issues: inout [ImportIssue]
    ) -> CurrencyCode {
        let key = ImportContext.normalizeName(name)
        if let existing = context.accounts[key] ?? newAccounts[key]?.currency {
            if let cellCurrency, cellCurrency != existing {
                issues.append(.currencyMismatch(account: name, accountCurrency: existing, cell: cellCurrency))
            }
            if context.accounts[key] == nil { issues.append(.newAccount(name)) }
            return existing
        }
        let currency = cellCurrency ?? fallback ?? context.baseCurrency
        newAccounts[key] = NewAccount(name: name, currency: currency)
        order.append(key)
        issues.append(.newAccount(name))
        return currency
    }
}

/// 날짜 셀 해석.
public enum DateCellParser {
    /// 지원 형식: 2024-01-02, 2024/1/2, 2024.01.02, 20240102, 2024년 1월 2일, 시각이 붙은 형식,
    /// 엑셀 날짜 일련번호(45293), 02/01/2024(order에 따라 일/월 순서 결정).
    public static func parse(_ text: String, order: ImportContext.AmbiguousDateOrder = .dayFirst) -> LocalDay? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // 엑셀 일련번호: 1899-12-30 기준 일수. 소수부는 시각이다.
        if trimmed.wholeMatch(of: /\d{5}(\.\d+)?/) != nil, let serial = Double(trimmed) {
            let base = LocalDay(year: 1899, month: 12, day: 30)!
            return base.adding(days: Int(serial.rounded(.down)))
        }

        // 시각 부분(공백 또는 'T' 뒤)은 버린다.
        let datePart = trimmed.split(whereSeparator: { $0 == " " || $0 == "T" }).first.map(String.init) ?? trimmed
        let source = trimmed.contains("년") ? trimmed : datePart
        let groups = source.split(whereSeparator: { !$0.isNumber }).map(String.init)

        if groups.count == 1, groups[0].count == 8, let n = Int(groups[0]) {
            return LocalDay(year: n / 10_000, month: n / 100 % 100, day: n % 100)
        }
        guard groups.count >= 3, let a = Int(groups[0]), let b = Int(groups[1]), let c = Int(groups[2]) else { return nil }
        if groups[0].count == 4 { return LocalDay(year: a, month: b, day: c) }
        if groups[2].count == 4 {
            return order == .dayFirst ? LocalDay(year: c, month: b, day: a) : LocalDay(year: c, month: a, day: b)
        }
        return nil
    }
}
