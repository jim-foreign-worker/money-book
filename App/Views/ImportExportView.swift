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
                Text("열: \(ImportField.templateFields.map(\.title).joined(separator: ", ")). 다른 머리글(거래일자, 적요 등)과 은행 내역의 출금·입금 열도 자동으로 알아봅니다.")
            }

            Section {
                NavigationLink { ReconcileView() } label: { Label("은행 명세서 대사", systemImage: "checkmark.rectangle.stack") }
            } header: {
                Text("대사")
            } footer: {
                Text("명세서 잔액을 검증하고, 결제·환불을 상계한 뒤 가계부와 맞춰 봅니다.")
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
            pending = PendingImport(fileName: url.lastPathComponent, table: table,
                                    context: try SpreadsheetService.importContext(context))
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
    let table: [[String]]
    let context: ImportContext
}
