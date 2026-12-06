import MoneyBookCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var ledgers: [Ledger]

    var body: some View {
        Form {
            Section("가계부") {
                NavigationLink { CategoriesView() } label: { Label("분류 관리", systemImage: "folder") }
                NavigationLink { RecurringRulesView() } label: { Label("고정 지출·수입", systemImage: "repeat") }
                NavigationLink { BudgetView() } label: { Label("예산", systemImage: "chart.bar.doc.horizontal") }
                NavigationLink { MessageAutomationHelpView() } label: { Label("카드 문자 자동 입력", systemImage: "message.badge") }
                NavigationLink { ReceivedMessagesView() } label: { Label("받은 문자", systemImage: "message") }
                #if os(iOS)
                NavigationLink { ImportExportView() } label: { Label("엑셀 · 은행 명세서 대사", systemImage: "tablecells") }
                #endif
            }
            if let ledger = ledgers.current {
                Section {
                    CurrencyPicker(title: "기준 통화", selection: Binding(
                        get: { ledger.baseCurrency },
                        set: { ledger.baseCurrency = $0; try? context.save() }
                    ))
                } footer: {
                    Text("통계와 총자산을 이 통화로 보여 줍니다. 바꿔도 거래 데이터는 그대로이고 환산만 다시 합니다.")
                }
            }
            LanguageSection()
            Section("동기화") {
                LabeledContent("iCloud", value: AppStore.cloudKitContainerID)
                Text("같은 Apple 계정으로 로그인한 iPhone·iPad·Mac에 자동으로 동기화됩니다.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("설정")
    }
}
