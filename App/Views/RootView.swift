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
            #if os(macOS)
            // iPhone은 탭이 5개를 넘으면 '더 보기'로 접히며 뒤로 버튼이 겹친다 → 엑셀은 설정 안에 둔다.
            Tab("엑셀", systemImage: "tablecells") {
                NavigationStack { ImportExportView() }
            }
            #endif
            Tab("설정", systemImage: "gearshape") {
                NavigationStack { SettingsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .task {
            AppStore.ensureDefaults(context)
            RecurringService.generateDue(context: context)
            await syncRatesIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                RecurringService.generateDue(context: context)
                Task { await syncRatesIfNeeded() }
            }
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
