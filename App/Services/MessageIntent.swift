import AppIntents
import Foundation
import MoneyBookCore
import SwiftData

/// 단축어 '자동화'에서 부르는 동작: 받은 카드·은행 문자(또는 메일 본문)를 읽어 거래로 저장한다.
/// iPhone은 다른 앱의 알림·문자를 앱이 직접 읽을 수 없어서, 사용자가 단축어 자동화로 문자 내용을 넘겨 준다.
struct AddTransactionFromMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "카드 문자로 거래 기록"
    static let description = IntentDescription("카드 승인·취소, 은행 입출금 문자를 읽어 머니북에 거래로 저장합니다.")
    static let openAppWhenRun = false

    @Parameter(title: "문자 내용")
    var message: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$message)를 거래로 기록")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AppStore.shared.mainContext
        let result = MessageRecorder.record(message, context: context)
        return .result(dialog: IntentDialog(stringLiteral: result))
    }
}

struct MoneyBookShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTransactionFromMessageIntent(),
                    phrases: ["\(.applicationName)에 카드 문자 기록", "Record card message in \(.applicationName)"],
                    shortTitle: "카드 문자 기록", systemImageName: "message.badge")
    }
}

/// 문자 한 건 → 거래 저장. 결과 문구를 돌려준다(단축어 알림에 보인다).
@MainActor
enum MessageRecorder {
    static func record(_ message: String, context: ModelContext, today: LocalDay = LocalDay(Date())) -> String {
        guard let draft = CardMessageParser.parse(message, today: today) else {
            return String(localized: "거래 금액을 찾지 못했습니다.")
        }
        let accounts = ((try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? [])
            .filter { !$0.isHidden }
        let matchedID = MessageAccountMatcher.match(draft, in: MessageMatching.candidates(accounts))
        let day = draft.day ?? today
        // Predicate 안에서는 바깥 값의 계산 속성(day.dayNumber)을 쓰지 않고 상수로 빼 둔다.
        let low = day.dayNumber - MessageMatching.cancellationLookbackDays
        let high = day.dayNumber
        let nearby = (try? context.fetch(FetchDescriptor<TransactionItem>(
            predicate: #Predicate { $0.dayNumber >= low && $0.dayNumber <= high }))) ?? []

        // 승인 취소: 원래 승인 거래를 찾으면 '확인 대기'로 표시만 한다. 문자는 누구나 보낼 수 있으므로
        // 받은 문자만으로 실제 기록을 지우지 않고, 사용자가 앱에서 확인해야 지운다.
        if draft.kind == .cancel, !MessageMatching.isDuplicate(draft, day: day, accountID: matchedID, in: nearby),
           let approval = MessageMatching.approval(for: draft, day: day, accountID: matchedID, in: nearby) {
            approval.pendingCancelMessage = draft.original
            try? context.save()
            return String(localized: "승인 취소 문자를 받았습니다. 원래 거래(\(MessageMatching.describe(approval)))는 머니북에서 확인하면 지웁니다.")
        }
        if draft.kind == .cancel, MessageMatching.isDuplicate(draft, day: day, accountID: matchedID, in: nearby) {
            return String(localized: "이미 받은 승인 취소 문자입니다.")
        }

        // 못 고르면 같은 통화의 첫 계좌.
        guard let account = accounts.first(where: { $0.id == matchedID }) ?? accounts.first(where: { $0.currency == draft.currency })
        else {
            return String(localized: "\(draft.currency.rawValue) 계좌가 없어 기록하지 못했습니다.")
        }
        if MessageMatching.isDuplicate(draft, day: day, accountID: account.id, in: nearby) {
            return String(localized: "이미 기록된 거래입니다.")
        }

        let prefill = TransactionPrefill(message: draft, accounts: accounts)
        let item = TransactionItem(day: day, kind: prefill.kind, amount: draft.amount, account: account)
        item.content = prefill.content
        item.sourceMessage = prefill.sourceMessage
        context.insert(item)
        try? context.save()

        var text = String(localized: "\(Money(draft.amount, draft.currency).formatted()) \(prefill.content) · \(account.name)에 기록했습니다.")
        if prefill.kind == .expense {
            let overruns = BudgetService.overruns(amount: 0, currency: draft.currency, day: day, category: nil,
                                                  excluding: nil, context: context)
            if !overruns.isEmpty { text += "\n⚠️ " + BudgetService.message(overruns) }
        }
        return text
    }
}
