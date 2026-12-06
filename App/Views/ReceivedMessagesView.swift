import MoneyBookCore
import SwiftData
import SwiftUI

/// 문자로 기록한 거래와 그 원문. 단축어 자동화로 들어온 것도 iCloud로 동기화돼 iPhone·Mac 어디서나 본다.
struct ReceivedMessagesView: View {
    @Query(filter: #Predicate<TransactionItem> { $0.sourceMessage != "" },
           sort: [SortDescriptor(\TransactionItem.createdAt, order: .reverse)])
    private var items: [TransactionItem]
    @State private var editing: TransactionItem?

    var body: some View {
        List {
            ForEach(items) { item in
                Button { editing = item } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        TransactionRow(item: item)
                        Text(item.sourceMessage)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(4)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                        Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("받은 문자가 없습니다", systemImage: "message",
                                       description: Text("문자 붙여넣기나 단축어 자동화로 기록하면 여기에 원문이 남습니다."))
            }
        }
        .navigationTitle("받은 문자")
        .sheet(item: $editing) { TransactionEditorView(item: $0) }
    }
}
