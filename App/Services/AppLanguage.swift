import Foundation
import SwiftUI

/// 앱 안 언어 설정. 시스템 언어를 따르거나 한국어·English·Tiếng Việt 중 하나로 고정한다.
/// AppleLanguages를 앱 설정에 덮어써 다음 실행부터 그 언어 번들을 쓴다(앱 재시작 필요).
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, ko, en, vi

    var id: String { rawValue }

    /// 언어 이름은 그 언어로 보여 준다(바꾼 뒤에도 찾을 수 있게).
    var title: String {
        switch self {
        case .system: String(localized: "시스템 설정 따르기")
        case .ko: "한국어"
        case .en: "English"
        case .vi: "Tiếng Việt"
        }
    }

    static let storageKey = "appLanguage"

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    func apply() {
        let defaults = UserDefaults.standard
        defaults.set(rawValue, forKey: Self.storageKey)
        if self == .system {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([rawValue], forKey: "AppleLanguages")
        }
    }
}

struct LanguageSection: View {
    @State private var selection = AppLanguage.current
    @State private var changed = false

    var body: some View {
        Section {
            Picker(selection: $selection) {
                ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
            } label: {
                Label("언어 / Language", systemImage: "globe")
            }
            .onChange(of: selection) { _, value in
                value.apply()
                changed = true
            }
        } footer: {
            if changed {
                Text("앱을 완전히 종료했다가 다시 열면 바뀐 언어로 보입니다. / Restart the app to apply. / Khởi động lại ứng dụng để áp dụng.")
                    .foregroundStyle(.orange)
            } else {
                Text("분류 이름처럼 직접 입력한 글자는 바뀌지 않습니다.")
            }
        }
    }
}
