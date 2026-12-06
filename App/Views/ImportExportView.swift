import MoneyBookCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// 엑셀 업로드(F23)·다운로드(F14).
struct ImportExportView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ImportBatch.createdAt, order: .reverse) private var batches: [ImportBatch]

    @State private var isImporting = false
    @State private var pending: PendingImport?
    @State private var errorMessage: String?

    @State private var exportFormat: SpreadsheetService.ExportFormat = .xlsx
    @State private var exportDocument: DataDocument?
    @State private var exportFileName = "money-book.xlsx"
    @State private var exportContentType: UTType = .xlsx
    @State private var isExporting = false
    @State private var undoTarget: ImportBatch?

    var body: some View {
        List {
            Section {
                Button { isImporting = true } label: { Label("엑셀·CSV 파일 가져오기", systemImage: "square.and.arrow.down") }
                Button {
                    startExport(data: ExportBuilder.templateXLSX(), name: "money-book-template.xlsx", type: .xlsx)
                } label: {
                    Label("업로드 템플릿 받기", systemImage: "doc.badge.plus")
                }
            } header: {
                Text("업로드")
            } footer: {
                Text("열: \(ImportField.allCases.map(\.title).joined(separator: ", ")). 다른 머리글(거래일자, 적요 등)도 자동으로 알아봅니다.")
            }

            Section("다운로드") {
                Picker("형식", selection: $exportFormat) {
                    Text("Excel (.xlsx)").tag(SpreadsheetService.ExportFormat.xlsx)
                    Text("CSV").tag(SpreadsheetService.ExportFormat.csv)
                }
                Button { exportAll() } label: { Label("전체 거래 내보내기", systemImage: "square.and.arrow.up") }
            }

            Section("업로드 기록") {
                if batches.isEmpty { Text("아직 없습니다.").foregroundStyle(.secondary) }
                ForEach(batches) { batch in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(batch.fileName)
                            Text("\(batch.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(batch.rowCount)건")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("되돌리기", role: .destructive) { undoTarget = batch }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .navigationTitle("엑셀")
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.xlsx, .commaSeparatedText, .plainText]) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: $isExporting, document: exportDocument, contentType: exportContentType,
                      defaultFilename: exportFileName) { _ in }
        .sheet(item: $pending) { ImportPreviewView(pending: $0) }
        .alert("오류", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("확인") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog("이 업로드로 들어온 거래 \(undoTarget?.rowCount ?? 0)건을 삭제할까요?",
                            isPresented: Binding(get: { undoTarget != nil }, set: { if !$0 { undoTarget = nil } }),
                            titleVisibility: .visible) {
            Button("삭제", role: .destructive) {
                if let batch = undoTarget { try? SpreadsheetService.undo(batch, context: context) }
                undoTarget = nil
            }
        } message: {
            Text("새로 만든 계좌와 분류는 남습니다.")
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let table = try SpreadsheetService.readTable(from: url)
            let preview = try SpreadsheetService.preview(table: table, context: context)
            pending = PendingImport(fileName: url.lastPathComponent, preview: preview)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportAll() {
        do {
            let data = try SpreadsheetService.export(format: exportFormat, range: nil, context: context)
            startExport(data: data, name: "money-book-\(LocalDay(Date()).iso).\(exportFormat.rawValue)",
                        type: exportFormat.contentType)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startExport(data: Data, name: String, type: UTType) {
        exportDocument = DataDocument(data: data)
        exportFileName = name
        exportContentType = type
        isExporting = true
    }
}

struct PendingImport: Identifiable {
    let id = UUID()
    let fileName: String
    let preview: ImportPreview
}

/// 업로드 미리보기: 오류·중복·새 계좌를 확인한 뒤 저장한다.
struct ImportPreviewView: View {
    let pending: PendingImport

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var includeDuplicates = false
    @State private var showOnlyProblems = false
    @State private var errorMessage: String?

    var body: some View {
        let preview = pending.preview
        let importCount = preview.importable.filter { includeDuplicates || !$0.isDuplicate }.count
        let rows = showOnlyProblems ? preview.rows.filter { !$0.issues.isEmpty } : preview.rows

        NavigationStack {
            List {
                Section {
                    LabeledContent("전체 행", value: "\(preview.rows.count)")
                    LabeledContent("가져올 행", value: "\(importCount)")
                    LabeledContent("오류(제외)", value: "\(preview.errorCount)")
                    LabeledContent("중복 의심", value: "\(preview.duplicateCount)")
                    Toggle("중복 의심 행도 가져오기", isOn: $includeDuplicates)
                    Toggle("문제 있는 행만 보기", isOn: $showOnlyProblems)
                }
                if !preview.newAccounts.isEmpty {
                    Section("새로 만들 계좌") {
                        ForEach(preview.newAccounts, id: \.self) { account in
                            LabeledContent(account.name, value: account.currency.rawValue)
                        }
                    }
                }
                Section("행") {
                    ForEach(rows.prefix(500)) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("\(row.id)행").font(.caption).foregroundStyle(.secondary)
                                Text(row.day?.iso ?? "-")
                                Text(row.kind?.title ?? "-")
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
            .navigationTitle(pending.fileName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(importCount)건 가져오기") {
                        do {
                            try SpreadsheetService.commit(preview, includeDuplicates: includeDuplicates,
                                                          fileName: pending.fileName, context: context)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(importCount == 0)
                }
            }
            .alert("저장하지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("확인") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 560)
        #endif
    }
}
