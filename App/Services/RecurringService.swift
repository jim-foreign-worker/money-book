import Foundation
import MoneyBookCore
import SwiftData

/// 고정 지출: 오늘까지 기록일이 지난 거래를 만든다(앱을 며칠 안 켜도 밀린 달을 채운다).
enum RecurringService {
    @MainActor
    @discardableResult
    static func generateDue(context: ModelContext, today: LocalDay = LocalDay(Date())) -> Int {
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let existingKeys = Set(((try? context.fetch(FetchDescriptor<TransactionItem>(
            predicate: #Predicate { $0.recurringKey != "" }))) ?? []).map(\.recurringKey))
        var created = 0
        for rule in rules where rule.isActive && rule.account != nil {
            for day in rule.schedule.occurrences(after: rule.lastGenerated, through: today) {
                rule.lastGeneratedDayNumber = day.dayNumber
                guard !existingKeys.contains(rule.key(for: day)) else { continue }
                let item = TransactionItem(day: day, kind: rule.kind, amount: rule.amount, account: rule.account)
                item.category = rule.category
                item.content = rule.content
                item.memo = rule.memo
                item.recurringKey = rule.key(for: day)
                context.insert(item)
                created += 1
            }
        }
        removeDuplicates(context)
        try? context.save()
        return created
    }

    /// 두 기기가 iCloud 동기화 전에 같은 달 거래를 각자 만든 경우 하나만 남긴다.
    @MainActor
    static func removeDuplicates(_ context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<TransactionItem>(
            predicate: #Predicate { $0.recurringKey != "" }, sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        var seen = Set<String>()
        for item in items where !seen.insert(item.recurringKey).inserted {
            context.delete(item)
        }
    }
}
