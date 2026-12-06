import MoneyBookCore
import SwiftData
import SwiftUI

/// iPhone은 아래 탭, iPad·Mac은 사이드바(기획서 '화면 구성').
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lastRateSyncDay") private var lastRateSyncDay = ""

    var body: some View {
        TabView {
            Tab("거래", systemImage: "list.bullet.rectangle") {
                NavigationStack { TransactionsView() }
            }
            Tab("자산", systemImage: "banknote") {
                NavigationStack { AccountsView() }
            }
            Tab("통계", systemImage: "chart.pie") {
                NavigationStack { StatisticsView() }
            }
            Tab("환율", systemImage: "dollarsign.arrow.circlepath") {
                NavigationStack { ExchangeRatesView() }
            }
            Tab("엑셀", systemImage: "tablecells") {
                NavigationStack { ImportExportView() }
            }
            #if os(iOS)
            Tab("설정", systemImage: "gearshape") {
                NavigationStack { SettingsView() }
            }
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .task {
            AppStore.ensureDefaults(context)
            await syncRatesIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await syncRatesIfNeeded() } }
        }
    }

    /// 하루 한 번 자동 갱신. 실패해도 조용히 넘어가고 다음 실행 때 다시 시도한다.
    private func syncRatesIfNeeded() async {
        let today = LocalDay(Date()).iso
        guard lastRateSyncDay != today else { return }
        if (try? await RateSyncService.sync(context: context)) != nil {
            lastRateSyncDay = today
        }
    }
}
