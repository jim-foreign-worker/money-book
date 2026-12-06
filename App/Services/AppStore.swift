import Foundation
import MoneyBookCore
import SwiftData
#if os(macOS)
import Security
#endif

enum AppStore {
    /// iCloud 컨테이너. Apple Developer 계정에서 만든 값으로 바꾸고 Config/*.entitlements와 맞춘다.
    static let cloudKitContainerID = "iCloud.com.example.moneybook"

    @MainActor
    static func makeContainer() -> ModelContainer {
        let schema = Schema(MoneyBookSchema.models)
        let localOnly = ProcessInfo.processInfo.environment["MONEYBOOK_LOCAL_ONLY"] == "1"
        // iCloud 권한 없이 CloudKit 저장소를 열면 throw가 아니라 프로세스가 강제 종료된다.
        if !localOnly && hasCloudKitEntitlement {
            do {
                let config = ModelConfiguration(schema: schema, cloudKitDatabase: .private(cloudKitContainerID))
                return try ModelContainer(for: schema, configurations: config)
            } catch {
                // 서명·iCloud 권한이 없는 개발 빌드: 기기 안에만 저장한다.
                print("CloudKit 저장소를 열지 못해 로컬 저장소를 씁니다: \(error)")
            }
        }
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("저장소를 열 수 없습니다: \(error)")
        }
    }

    /// 서명할 때 iCloud 컨테이너 권한이 들어갔는지. (서명 없는 확인용 빌드에는 없다.)
    static var hasCloudKitEntitlement: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(
                task, "com.apple.developer.icloud-container-identifiers" as CFString, nil)
        else { return false }
        return (value as? [String])?.contains(cloudKitContainerID) == true
        #else
        // iOS 앱은 서명 없이 기기에서 돌지 않는다. 서명 없는 시뮬레이터 빌드는 MONEYBOOK_LOCAL_ONLY=1로 실행한다.
        return true
        #endif
    }

    /// 첫 실행 기본값. 기존 데이터가 iCloud에서 아직 안 내려온 새 기기에서도 실행되므로
    /// 중복이 생길 수 있다 → `deduplicateLedgers`로 정리한다(기획서 오픈 이슈).
    @MainActor
    static func ensureDefaults(_ context: ModelContext) {
        let ledgers = (try? context.fetch(FetchDescriptor<Ledger>())) ?? []
        if ledgers.isEmpty {
            let base = CurrencyCode(Locale.current.currency?.identifier ?? "KRW") ?? .krw
            context.insert(Ledger(baseCurrency: base))
            context.insert(Account(name: "현금", currency: base))
        }
        deduplicateLedgers(context)

        let categoryCount = (try? context.fetchCount(FetchDescriptor<CategoryItem>())) ?? 0
        if categoryCount == 0 {
            for (i, name) in defaultExpenseCategories.enumerated() { context.insert(CategoryItem(name: name, kind: .expense, sortOrder: i)) }
            for (i, name) in defaultIncomeCategories.enumerated() { context.insert(CategoryItem(name: name, kind: .income, sortOrder: i)) }
        }
        try? context.save()
    }

    /// 첫 실행 때 만드는 분류. 이후에는 사용자가 분류 관리에서 자유롭게 고친다.
    static let defaultExpenseCategories = [
        "식비", "교통/차량", "문화생활", "간식비", "패션/미용", "생활용품", "주거/통신", "건강", "교육", "경조사/회비",
        "부모님", "기타", "공과금", "회사환급", "세금", "기부금", "회사 관련", "친목", "선물",
    ]
    static let defaultIncomeCategories = ["월급", "부수입", "용돈", "상여", "금융소득", "기타", "환급금", "축의금"]

    /// 가장 먼저 만든 Ledger 하나만 남긴다.
    @MainActor
    static func deduplicateLedgers(_ context: ModelContext) {
        let ledgers = (try? context.fetch(FetchDescriptor<Ledger>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        for extra in ledgers.dropFirst() { context.delete(extra) }
    }
}

extension Array where Element == Ledger {
    /// 현재 가계부(가장 먼저 만든 것).
    var current: Ledger? { self.min { $0.createdAt < $1.createdAt } }
    var baseCurrency: CurrencyCode { current?.baseCurrency ?? .krw }
}

extension Array where Element == ExchangeRateRecord {
    var table: ExchangeRateTable { ExchangeRateTable(rates: compactMap(\.rate)) }
}
