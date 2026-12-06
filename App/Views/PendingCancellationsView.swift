import MoneyBookCore
import SwiftData
import SwiftUI

/// 단축어 자동화로 받은 승인 취소 문자 중 아직 확인하지 않은 것.
/// 문자는 누구나 보낼 수 있으므로, 사용자가 원래 거래와 문자를 보고 직접 지울지 정한다.
struct PendingCancellationsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<TransactionItem> { $0.pendingCancelMessage != "" },
           sort: \TransactionItem.dayNumber, order: .reverse)
    private var pending: [TransactionItem]

    var body: some View {
        NavigationStack {
            List {
                if pending.isEmpty {
                    Text("확인할 승인 취소가 없습니다").foregroundStyle(.secondary)
                }
                ForEach(pending) { item in
                    Section {
                        LabeledContent("원래 거래", value: MessageMatching.describe(item))
                        if let account = item.account?.name { LabeledContent("계좌", value: account) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("받은 승인 취소 문자").font(.caption).foregroundStyle(.secondary)
                            Text(item.pendingCancelMessage).font(.callout).textSelection(.enabled)
                        }
                        HStack {
                            Button("원래 거래 지우기", role: .destructive) {
                                MessageMatching.confirmPendingCancellation(item, context: context)
                            }
                            Spacer()
                            Button("무시") { MessageMatching.dismissPendingCancellation(item, context: context) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("확인할 승인 취소")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Text("내가 쓴 카드의 실제 취소 문자인지 확인하세요. 모르는 번호에서 온 문자라면 '무시'를 누르세요.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding()
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }
}
