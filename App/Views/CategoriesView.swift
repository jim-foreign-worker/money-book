import MoneyBookCore
import SwiftData
import SwiftUI

/// 수입·지출 분류 관리: 추가 · 이름 변경 · 삭제 · 순서 바꾸기 · 소분류.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    @State private var kind: TransactionKind = .expense
    @State private var prompt: NamePrompt?
    @State private var nameText = ""
    @State private var deleting: CategoryItem?

    /// 이름 입력 알림을 띄우는 이유.
    private enum NamePrompt: Identifiable {
        case add(parent: CategoryItem?)
        case rename(CategoryItem)

        var id: String {
            switch self {
            case .add(let parent): "add-\(parent?.id.uuidString ?? "top")"
            case .rename(let item): "rename-\(item.id.uuidString)"
            }
        }
    }

    var body: some View {
        let tops = categories.filter { $0.parent == nil && $0.kind == kind }
        List {
            Section {
                Picker("구분", selection: $kind) {
                    Text("지출").tag(TransactionKind.expense)
                    Text("수입").tag(TransactionKind.income)
                }
                .pickerStyle(.segmented)
            }
            Section {
                ForEach(tops) { top in
                    row(top)
                    ForEach((top.children ?? []).sorted { $0.sortOrder < $1.sortOrder }) { child in
                        row(child).padding(.leading, 20)
                    }
                }
                .onMove { from, to in move(tops, from: from, to: to) }
                Button { begin(.add(parent: nil)) } label: { Label("\(kind.localizedTitle) 분류 추가", systemImage: "plus") }
            } footer: {
                Text("눌러서 이름을 바꾸고, 길게 누르면(Mac은 오른쪽 클릭) 소분류 추가·삭제를 할 수 있습니다. 분류를 지워도 거래는 지워지지 않고 '미분류'가 됩니다.")
            }
        }
        .navigationTitle("분류 관리")
        #if os(iOS)
        .toolbar { EditButton() }
        #endif
        .alert(promptTitle, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("이름", text: $nameText)
            Button("취소", role: .cancel) { prompt = nil }
            Button("저장") { commitName() }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("삭제", role: .destructive) { confirmDelete() }
        } message: {
            Text(deleteMessage)
        }
    }

    private func row(_ item: CategoryItem) -> some View {
        Button { begin(.rename(item)) } label: {
            HStack {
                Text(item.name).foregroundStyle(.primary)
                Spacer()
                let count = usage(item)
                if count > 0 { Text("\(count)건").font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { begin(.rename(item)) } label: { Label("이름 변경", systemImage: "pencil") }
            if item.parent == nil {
                Button { begin(.add(parent: item)) } label: { Label("소분류 추가", systemImage: "plus") }
            }
            Button(role: .destructive) { deleting = item } label: { Label("삭제", systemImage: "trash") }
        }
        .swipeActions {
            Button(role: .destructive) { deleting = item } label: { Label("삭제", systemImage: "trash") }
        }
    }

    private func usage(_ item: CategoryItem) -> Int {
        (item.transactions ?? []).count + (item.children ?? []).reduce(0) { $0 + ($1.transactions ?? []).count }
    }

    private var promptTitle: String {
        switch prompt {
        case .add(let parent?): String(localized: "'\(parent.name)' 소분류 추가")
        case .add(nil): String(localized: "\(kind.localizedTitle) 분류 추가")
        case .rename: String(localized: "이름 변경")
        case nil: ""
        }
    }

    private var deleteTitle: String { deleting.map { String(localized: "'\($0.name)' 삭제") } ?? "" }

    private var deleteMessage: String {
        guard let deleting else { return "" }
        let count = usage(deleting)
        return count == 0 ? String(localized: "이 분류를 삭제합니다.")
            : String(localized: "이 분류를 쓰는 거래 \(count)건은 지워지지 않고 미분류가 됩니다.")
    }

    private func begin(_ value: NamePrompt) {
        if case .rename(let item) = value { nameText = item.name } else { nameText = "" }
        prompt = value
    }

    private func commitName() {
        let name = nameText.trimmingCharacters(in: .whitespaces)
        defer { prompt = nil }
        guard !name.isEmpty, let prompt else { return }
        switch prompt {
        case .rename(let item):
            item.name = name
        case .add(let parent):
            let siblings = parent.map { $0.children ?? [] } ?? categories.filter { $0.parent == nil && $0.kind == kind }
            let order = (siblings.map(\.sortOrder).max() ?? -1) + 1
            context.insert(CategoryItem(name: name, kind: parent?.kind ?? kind, parent: parent, sortOrder: order))
        }
        try? context.save()
    }

    private func confirmDelete() {
        guard let item = deleting else { return }
        // 소분류까지 함께 지워지므로, 그 거래들도 미분류로 돌린다.
        for child in item.children ?? [] { for t in child.transactions ?? [] { t.category = nil } }
        for t in item.transactions ?? [] { t.category = nil }
        context.delete(item)
        try? context.save()
        deleting = nil
    }

    private func move(_ tops: [CategoryItem], from: IndexSet, to: Int) {
        var ordered = tops
        ordered.move(fromOffsets: from, toOffset: to)
        for (index, item) in ordered.enumerated() { item.sortOrder = index }
        try? context.save()
    }
}
