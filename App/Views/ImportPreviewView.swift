import MoneyBookCore
import SwiftData
import SwiftUI

/// 업로드 미리보기(F23): 머리글 행·열 매핑을 확인·수정하고, 오류·중복·새 계좌를 본 뒤 저장한다.
struct ImportPreviewView: View {
    let pending: PendingImport

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var headerRow: Int
    @State private var mapping: ColumnMapping
    @State private var preview: ImportPreview
    @State private var includeDuplicates = false
    @State private var showOnlyProblems = false
    @State private var errorMessage: String?

    init(pending: PendingImport) {
        self.pending = pending
        let headerRow = ImportParser.detectHeaderRow(pending.table)
        let header = pending.table.indices.contains(headerRow) ? pending.table[headerRow] : []
        let mapping = SavedMappings.load(header: header) ?? ColumnMapping.detect(header: header)
        _headerRow = State(initialValue: headerRow)
        _mapping = State(initialValue: mapping)
        _preview = State(initialValue: ImportParser.preview(table: pending.table, headerRow: headerRow,
                                                            mapping: mapping, context: pending.context))
    }

    var body: some View {
        let missing = mapping.missingRequired
        let importCount = missing.isEmpty ? preview.importable.filter { includeDuplicates || !$0.isDuplicate }.count : 0

        NavigationStack {
            Form {
                mappingSection(missing: missing)
                summarySection(importCount: importCount)
                if !preview.newAccounts.isEmpty && missing.isEmpty {
                    Section("새로 만들 계좌") {
                        ForEach(preview.newAccounts, id: \.self) { account in
                            LabeledContent(account.name, value: account.currency.rawValue)
                        }
                    }
                }
                if missing.isEmpty { rowsSection }
            }
            .formStyle(.grouped)
            .navigationTitle(pending.fileName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(importCount)건 가져오기", action: commit).disabled(importCount == 0)
                }
            }
            .onChange(of: headerRow) { _, row in
                mapping = SavedMappings.load(header: header(at: row)) ?? ColumnMapping.detect(header: header(at: row))
                recompute()
            }
            .onChange(of: mapping) { _, _ in recompute() }
            .alert("저장하지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("확인") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 640)
        #endif
    }

    // MARK: - 열 매핑

    private func mappingSection(missing: [ImportField]) -> some View {
        Section {
            Picker("머리글 행", selection: $headerRow) {
                ForEach(Array(pending.table.indices.prefix(20)), id: \.self) { index in
                    Text("\(index + 1)행: \(rowSummary(pending.table[index]))").tag(index)
                }
            }
            ForEach(ImportField.mappingOrder, id: \.self) { field in
                Picker(selection: binding(for: field)) {
                    Text("사용 안 함").tag(nil as Int?)
                    ForEach(columnIndices, id: \.self) { column in
                        Text(columnLabel(column)).tag(Optional(column))
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(field.title)
                        if let note = note(for: field) {
                            Text(note).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button("자동 인식으로 되돌리기") { mapping = ColumnMapping.detect(header: header(at: headerRow)) }
        } header: {
            Text("열 매핑")
        } footer: {
            if missing.isEmpty {
                Text(mapping.usesSplitAmount
                     ? "출금 열에 값이 있으면 지출, 입금 열에 값이 있으면 수입으로 읽습니다(구분 열이 있으면 구분이 우선). 한 열은 한 항목에만 지정되고, 가져오면 이 매핑을 기억합니다."
                     : "한 열은 한 항목에만 지정됩니다. 가져오면 이 매핑을 기억했다가 같은 머리글의 파일에 다시 씁니다. 구분 열이 없으면 금액 부호로 판단합니다(음수 = 지출). 은행 내역처럼 출금·입금 열이 나뉘어 있으면 금액 대신 출금·입금을 지정하세요.")
            } else {
                Text("필수 항목을 지정하세요: \(missing.map { $0 == .amount ? "금액(또는 출금·입금)" : $0.title }.joined(separator: ", "))")
                    .foregroundStyle(.red)
            }
        }
    }

    private func note(for field: ImportField) -> String? {
        switch field {
        case .date, .account: "필수"
        case .amount: "필수 · 또는 출금/입금"
        case .withdrawal, .deposit: "금액 대신"
        default: nil
        }
    }

    private func binding(for field: ImportField) -> Binding<Int?> {
        Binding(get: { mapping.columns[field] }, set: { mapping.assign(field, to: $0) })
    }

    private var columnIndices: [Int] {
        let width = pending.table.dropFirst(headerRow).prefix(50).map(\.count).max() ?? 0
        return Array(0..<width)
    }

    /// "B · 거래일자 (예: 2024-01-02)"
    private func columnLabel(_ column: Int) -> String {
        let title = header(at: headerRow).indices.contains(column) ? header(at: headerRow)[column] : ""
        let sample = pending.table.dropFirst(headerRow + 1).lazy
            .compactMap { $0.indices.contains(column) ? $0[column] : nil }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var label = XLSXColumn.letters(column)
        label += " · " + (title.isEmpty ? "(머리글 없음)" : title)
        if let sample { label += " (예: \(sample.prefix(20)))" }
        return label
    }

    private func header(at row: Int) -> [String] {
        pending.table.indices.contains(row) ? pending.table[row] : []
    }

    private func rowSummary(_ row: [String]) -> String {
        let text = row.filter { !$0.isEmpty }.prefix(4).joined(separator: " | ")
        return text.isEmpty ? "(빈 행)" : String(text.prefix(60))
    }

    // MARK: - 요약·행

    private func summarySection(importCount: Int) -> some View {
        Section("요약") {
            LabeledContent("전체 행", value: "\(preview.rows.count)")
            LabeledContent("가져올 행", value: "\(importCount)")
            LabeledContent("오류(제외)", value: "\(preview.errorCount)")
            LabeledContent("중복 의심", value: "\(preview.duplicateCount)")
            Toggle("중복 의심 행도 가져오기", isOn: $includeDuplicates)
            Toggle("문제 있는 행만 보기", isOn: $showOnlyProblems)
        }
    }

    private var rowsSection: some View {
        let rows = showOnlyProblems ? preview.rows.filter { !$0.issues.isEmpty } : preview.rows
        return Section("행") {
            ForEach(rows.prefix(500)) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(row.id)행").font(.caption).foregroundStyle(.secondary)
                        Text(row.day?.iso ?? "-")
                        Text(row.kind?.localizedTitle ?? "-")
                        Spacer()
                        if let amount = row.amount, let currency = row.currency {
                            AmountText(money: Money(amount, currency), kind: row.kind)
                        }
                    }
                    Text([row.account, row.counterAccount.map { "→ \($0)" }, row.category, row.content]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(row.issues, id: \.self) { issue in
                        Text(issue.message).font(.caption).foregroundStyle(issue.isBlocking ? .red : .orange)
                    }
                }
            }
            if rows.count > 500 { Text("… 외 \(rows.count - 500)행").foregroundStyle(.secondary) }
        }
    }

    private func recompute() {
        preview = ImportParser.preview(table: pending.table, headerRow: headerRow, mapping: mapping, context: pending.context)
    }

    private func commit() {
        do {
            try SpreadsheetService.commit(preview, includeDuplicates: includeDuplicates,
                                          fileName: pending.fileName, context: context)
            SavedMappings.save(mapping, header: header(at: headerRow))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 머리글이 같은 파일(같은 은행·카드사 양식)에 쓴 매핑을 기억한다.
/// 기기 설정(UserDefaults)에만 두고 iCloud로는 동기화하지 않는다.
enum SavedMappings {
    private static let prefix = "importMapping."

    static func load(header: [String]) -> ColumnMapping? {
        guard let key = key(header), let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ColumnMapping.self, from: data)
    }

    static func save(_ mapping: ColumnMapping, header: [String]) {
        guard let key = key(header), let data = try? JSONEncoder().encode(mapping) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private static func key(_ header: [String]) -> String? {
        let normalized = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard normalized.contains(where: { !$0.isEmpty }) else { return nil }
        return prefix + normalized.joined(separator: "\u{1F}")
    }
}
