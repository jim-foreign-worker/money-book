import Foundation
import MoneyBookCore
import SwiftData

/// 카드·은행 문자로 거래를 넣을 때 쓰는 공통 규칙: 계좌 후보, 중복 판정, 승인 취소의 원래 거래 찾기.
/// 단축어 자동 입력·붙여넣기·모아서 붙여넣기가 모두 같은 규칙을 쓴다.
@MainActor
enum MessageMatching {
    /// 승인 취소가 원래 승인을 찾아보는 기간(취소일 포함 이전 n일).
    static let cancellationLookbackDays = 60

    static func candidates(_ accounts: [Account]) -> [MessageAccountMatcher.Candidate] {
        accounts.filter { !$0.isHidden }.map {
            MessageAccountMatcher.Candidate(id: $0.id, name: $0.name, currency: $0.currency,
                                            isCard: $0.kind == .creditCard || $0.kind == .checkCard)
        }
    }

    /// 문자에서 만들 거래 구분. 승인 취소는 원래 승인을 못 찾았을 때만 수입으로 넣는다.
    static func kind(of draft: MessageDraft) -> TransactionKind {
        draft.kind == .expense ? .expense : .income
    }

    /// 이미 기록한 문자인지: 원문이 같거나, 같은 날·금액·계좌·구분의 거래가 있으면 중복.
    /// (구분을 함께 봐서 같은 날 같은 금액의 승인과 승인 취소를 중복으로 보지 않는다.)
    static func isDuplicate(_ draft: MessageDraft, day: LocalDay, accountID: UUID?, in items: [TransactionItem]) -> Bool {
        let original = normalize(draft.original)
        if draft.kind == .cancel && !original.isEmpty && processedCancellations.contains(original) { return true }
        let kind = kind(of: draft)
        return items.contains { item in
            if !original.isEmpty && normalize(item.sourceMessage) == original { return true }
            if !original.isEmpty && normalize(item.pendingCancelMessage) == original { return true }
            guard let accountID else { return false }
            return item.dayNumber == day.dayNumber && item.amount == draft.amount && item.kind == kind
                && item.account?.id == accountID
        }
    }

    /// 승인 취소에 맞는 원래 승인 거래: 같은 금액의 지출, 취소일 이전 60일 안.
    /// 계좌를 알면 같은 계좌, 모르면 가맹점 이름이 같아야 한다(엉뚱한 거래를 지우지 않게).
    /// 가맹점 이름이 같은 것 → 최근 것 순으로 고른다.
    static func approval(for draft: MessageDraft, day: LocalDay, accountID: UUID?, in items: [TransactionItem],
                         excluding: Set<UUID> = []) -> TransactionItem? {
        guard draft.kind == .cancel else { return nil }
        let low = day.dayNumber - cancellationLookbackDays
        let merchant = draft.merchant.map(normalize) ?? ""
        func sameMerchant(_ item: TransactionItem) -> Bool { !merchant.isEmpty && normalize(item.content).contains(merchant) }
        let matches = items.filter { item in
            item.kind == .expense && item.amount == draft.amount && item.currency == draft.currency
                && item.dayNumber <= day.dayNumber && item.dayNumber >= low && !excluding.contains(item.id)
                && item.pendingCancelMessage.isEmpty
                && (accountID.map { item.account?.id == $0 } ?? sameMerchant(item))
        }
        return matches.max { a, b in
            if sameMerchant(a) != sameMerchant(b) { return sameMerchant(b) }
            return (a.dayNumber, a.createdAt) < (b.dayNumber, b.createdAt)
        }
    }

    /// 같이 붙여 넣은 문자 중 승인 취소에 맞는 승인(같은 규칙: 금액·통화·날짜, 계좌 또는 가맹점).
    static func isApproval(_ approval: MessageDraft, approvalAccountID: UUID?, for cancel: MessageDraft,
                           cancelAccountID: UUID?, today: LocalDay) -> Bool {
        guard approval.kind == .expense, cancel.kind == .cancel, approval.amount == cancel.amount,
              approval.currency == cancel.currency, (approval.day ?? today) <= (cancel.day ?? today) else { return false }
        if let cancelAccountID { return approvalAccountID == cancelAccountID }
        let merchant = cancel.merchant.map(normalize) ?? ""
        return !merchant.isEmpty && normalize(approval.merchant ?? "").contains(merchant)
    }

    /// 승인 취소로 원래 거래를 지웠다는 기록. 같은 취소 문자가 다시 와도 수입으로 넣지 않게 한다.
    /// (이 기기의 단축어·붙여넣기만 대상이라 iCloud로 동기화하지 않는다. 최근 200건만 남긴다.)
    static func rememberCancellation(_ draft: MessageDraft) { rememberCancellation(text: draft.original) }

    static func rememberCancellation(text: String) {
        let original = normalize(text)
        guard !original.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: cancellationsKey) ?? []
        list.removeAll { $0 == original }
        list.append(original)
        UserDefaults.standard.set(Array(list.suffix(200)), forKey: cancellationsKey)
    }

    /// 확인 대기 중인 승인 취소를 받아들여 원래 거래를 지운다.
    static func confirmPendingCancellation(_ item: TransactionItem, context: ModelContext) {
        rememberCancellation(text: item.pendingCancelMessage)
        context.delete(item)
        try? context.save()
    }

    /// 확인 대기 중인 승인 취소를 무시한다(거래는 그대로, 같은 문자가 다시 와도 다시 묻지 않는다).
    static func dismissPendingCancellation(_ item: TransactionItem, context: ModelContext) {
        rememberCancellation(text: item.pendingCancelMessage)
        item.pendingCancelMessage = ""
        try? context.save()
    }

    /// "12월 5일 · 김밥천국 ₩8,500"
    static func describe(_ item: TransactionItem) -> String {
        let name = item.content.isEmpty ? (item.category?.name ?? String(localized: "미분류")) : item.content
        return "\(item.day.displayTitle) · \(name) \(Money(item.amount, item.currency).formatted())"
    }

    static func normalize(_ text: String) -> String { text.filter { !$0.isWhitespace }.lowercased() }

    private static let cancellationsKey = "processedCancellations"
    private static var processedCancellations: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: cancellationsKey) ?? [])
    }
}
