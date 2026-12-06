import MoneyBookCore
import SwiftUI
import UniformTypeIdentifiers

/// 금액 표시. 수입은 파란색, 지출은 빨간색(국내 가계부 관례).
struct AmountText: View {
    let money: Money
    var kind: TransactionKind?

    var body: some View {
        Text(money.formatted())
            .monospacedDigit()
            .foregroundStyle(color)
    }

    private var color: Color {
        switch kind {
        case .income: .blue
        case .expense: .red
        default: .primary
        }
    }
}

/// 월 이동 막대.
struct MonthPicker: View {
    @Binding var month: YearMonth

    var body: some View {
        HStack(spacing: 12) {
            Button { month = month.previous } label: { Image(systemName: "chevron.left") }
            Text("\(String(month.year))년 \(month.month)월")
                .font(.headline)
                .monospacedDigit()
                .frame(minWidth: 110)
            Button { month = month.next } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.borderless)
    }
}

/// 통화 선택.
struct CurrencyPicker: View {
    let title: String
    @Binding var selection: CurrencyCode

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { code in
                Text("\(code.rawValue) · \(code.localizedName())").tag(code)
            }
        }
    }

    private var options: [CurrencyCode] {
        CurrencyCode.common.contains(selection) ? CurrencyCode.common : [selection] + CurrencyCode.common
    }
}

/// 내보내기용 파일.
struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.xlsx, .commaSeparatedText] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension LocalDay {
    var displayTitle: String {
        startDate().formatted(.dateTime.month().day().weekday(.abbreviated))
    }
}
