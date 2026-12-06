import SwiftUI

/// 카드 문자 자동 입력 설정 방법(단축어 자동화).
struct MessageAutomationHelpView: View {
    var body: some View {
        Form {
            Section {
                Text("iPhone은 앱이 문자나 다른 앱 알림을 직접 읽지 못하게 막아 두었습니다. 대신 단축어 앱의 '자동화'로 카드 문자가 올 때 내용을 머니북에 넘기면 자동으로 기록됩니다.")
                    .font(.callout)
            }
            Section("설정 방법 (iPhone)") {
                step(1, "단축어 앱 → 자동화 → 새로운 자동화")
                step(2, "'메시지' 선택 → '보낸 사람'에 카드사·은행 번호를 꼭 지정하고, '메시지 내용 포함'에 \"승인\" (베트남 은행이면 \"VND\") 입력")
                step(3, "'즉시 실행' 선택")
                step(4, "동작 추가 → 머니북 → '카드 문자로 거래 기록'")
                step(5, "'문자 내용'에 단축어 입력의 '메시지'를 넣고 완료")
            }
            Section {
                Text("문자는 누구나 보낼 수 있습니다. 보낸 사람을 지정하지 않으면 다른 사람이 보낸 가짜 문자도 기록됩니다.")
                Text("승인 취소 문자는 바로 지우지 않고 '확인할 승인 취소'로 모아 둡니다. 거래 화면에서 확인해야 원래 거래를 지웁니다.")
            } header: {
                Text("안전하게 쓰기")
            }
            Section {
                Text("메일로 오는 은행 알림도 같은 방법으로 '메일' 자동화에 연결할 수 있습니다. 메일은 보낸 사람을 속이기 쉬우니 문자 자동화를 먼저 쓰세요.")
                Text("자동 입력이 어려우면 문자를 복사한 뒤 거래 화면 아래 붙여넣기 버튼을 누르세요. 여러 건은 '모아서 붙여넣기'로 한 번에 넣을 수 있습니다.")
            } header: {
                Text("다른 방법")
            }
            Section {
                Text("은행 앱 푸시 알림은 iPhone에서 읽을 방법이 없습니다. 은행 앱 설정에서 문자(SMS) 또는 메일 알림을 켜 두면 위 방법으로 자동 입력할 수 있습니다.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("카드 문자 자동 입력")
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)").font(.caption.bold()).frame(width: 20, height: 20)
                .background(Color.accentColor.opacity(0.2), in: Circle())
            Text(text).font(.callout)
        }
    }
}
