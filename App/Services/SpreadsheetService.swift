import Foundation
import MoneyBookCore
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    static let xlsx = UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet", conformingTo: .data)
}

enum SpreadsheetError: LocalizedError {
    case unreadableFile
    case emptyFile
    case missingColumns([ImportField])

    var errorDescription: String? {
        switch self {
        case .unreadableFile: "파일을 읽을 수 없습니다. .xlsx 또는 .csv 파일인지 확인해 주세요."
        case .emptyFile: "파일에 내용이 없습니다."
        case .missingColumns(let fields): "필수 열이 없습니다: \(fields.map(\.title).joined(separator: ", "))"
        }
    }
}

/// 엑셀 업로드(F23)·다운로드(F14)를 SwiftData와 잇는다.
@MainActor
enum SpreadsheetService {
    /// 파일을 읽어 표로 만든다.
    static func readTable(from url: URL) throws -> [[String]] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)

        let table: [[String]]
        if url.pathExtension.lowercased() == "xlsx" {
            guard let sheet = try XLSXReader.read(data).first else { throw SpreadsheetError.emptyFile }
            table = sheet.rows
        } else {
            guard let text = CSV.decode(data) else { throw SpreadsheetError.unreadableFile }
            table = CSV.parse(text)
        }
        guard !table.isEmpty else { throw SpreadsheetError.emptyFile }
        return table
    }

    static func preview(table: [[String]], context: ModelContext) throws -> ImportPreview {
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let transactions = try context.fetch(FetchDescriptor<TransactionItem>())
        let ledgers = try context.fetch(FetchDescriptor<Ledger>())
        let importContext = ImportContext(
            baseCurrency: ledgers.baseCurrency,
            accounts: Dictionary(accounts.map { ($0.name, $0.currency) }, uniquingKeysWith: { a, _ in a }),
            existingFingerprints: Set(transactions.map(\.fingerprint))
        )
        let preview = ImportParser.preview(table: table, context: importContext)
        if !preview.mapping.missingRequired.isEmpty { throw SpreadsheetError.missingColumns(preview.mapping.missingRequired) }
        return preview
    }

    /// 미리보기에서 확인한 행을 저장한다. 새 계좌·분류를 만들고, 한 번의 업로드를 ImportBatch로 묶는다.
    @discardableResult
    static func commit(_ preview: ImportPreview, includeDuplicates: Bool, fileName: String,
                       context: ModelContext) throws -> ImportBatch {
        var accounts = Dictionary(
            try context.fetch(FetchDescriptor<Account>()).map { (ImportContext.normalizeName($0.name), $0) },
            uniquingKeysWith: { a, _ in a })
        for new in preview.newAccounts where accounts[ImportContext.normalizeName(new.name)] == nil {
            let account = Account(name: new.name, currency: new.currency, sortOrder: accounts.count)
            context.insert(account)
            accounts[ImportContext.normalizeName(new.name)] = account
        }

        var categories = try context.fetch(FetchDescriptor<CategoryItem>())
        func category(kind: TransactionKind, name: String, sub: String) -> CategoryItem? {
            guard !name.isEmpty else { return nil }
            let top = categories.first { $0.parent == nil && $0.kind == kind && $0.name == name } ?? {
                let created = CategoryItem(name: name, kind: kind, sortOrder: 100)
                context.insert(created)
                categories.append(created)
                return created
            }()
            guard !sub.isEmpty else { return top }
            return categories.first { $0.parent == top && $0.name == sub } ?? {
                let created = CategoryItem(name: sub, kind: kind, parent: top)
                context.insert(created)
                categories.append(created)
                return created
            }()
        }

        let batch = ImportBatch(fileName: fileName)
        context.insert(batch)
        var count = 0
        for row in preview.importable where includeDuplicates || !row.isDuplicate {
            guard let day = row.day, let kind = row.kind, let amount = row.amount,
                  let account = accounts[ImportContext.normalizeName(row.account)] else { continue }
            let item = TransactionItem(day: day, kind: kind, amount: amount, account: account)
            item.counterAccount = row.counterAccount.flatMap { accounts[ImportContext.normalizeName($0)] }
            item.incomingAmount = row.incomingAmount
            item.category = category(kind: kind, name: row.category, sub: row.subcategory)
            item.content = row.content
            item.memo = row.memo
            item.tags = row.tags
            item.importBatch = batch
            context.insert(item)
            count += 1
        }
        batch.rowCount = count
        try context.save()
        return batch
    }

    /// 업로드 되돌리기: 그 업로드로 들어온 거래를 모두 지운다(새로 만든 계좌·분류는 남긴다).
    static func undo(_ batch: ImportBatch, context: ModelContext) throws {
        for item in batch.transactions ?? [] { context.delete(item) }
        context.delete(batch)
        try context.save()
    }

    enum ExportFormat: String, CaseIterable, Identifiable {
        case xlsx, csv
        var id: String { rawValue }
        var contentType: UTType { self == .xlsx ? .xlsx : .commaSeparatedText }
    }

    static func export(format: ExportFormat, range: ClosedRange<LocalDay>?, context: ModelContext) throws -> Data {
        let items = try context.fetch(FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.dayNumber)]))
        let rates = try context.fetch(FetchDescriptor<ExchangeRateRecord>()).table
        let base = try context.fetch(FetchDescriptor<Ledger>()).baseCurrency
        let rows: [ExportRow] = items.compactMap { item in
            guard let record = item.record, range?.contains(record.day) ?? true else { return nil }
            return ExportRow(record: record, accountName: item.account?.name ?? "",
                             counterAccountName: item.counterAccount?.name, counterCurrency: item.counterAccount?.currency,
                             memo: item.memo, tags: item.tags)
        }
        switch format {
        case .xlsx: return ExportBuilder.xlsx(rows: rows, baseCurrency: base, rates: rates)
        case .csv: return ExportBuilder.csv(rows: rows, baseCurrency: base, rates: rates)
        }
    }
}
