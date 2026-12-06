import Foundation

/// CSV 읽기·쓰기 (RFC 4180).
///
/// 읽기: UTF-8(BOM 유무), UTF-16(BOM), CP949/EUC-KR(국내 은행·카드사 내역) 자동 판별, 구분자 자동 판별.
/// 쓰기: 엑셀에서 한글이 깨지지 않도록 UTF-8 BOM, 줄바꿈은 CRLF.
public enum CSV {
    public static func decode(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        for encoding in [CFStringEncodings.dosKorean, .EUC_KR] {
            let ns = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
            if let text = String(data: data, encoding: String.Encoding(rawValue: ns)) { return text }
        }
        return nil
    }

    public static func parse(_ text: String, delimiter: Character? = nil) -> [[String]] {
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        let delimiter = delimiter ?? detectDelimiter(chars)

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if inQuotes {
                if ch == "\"" {
                    if index + 1 < chars.count, chars[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else if ch == "\"" && field.isEmpty {
                inQuotes = true
            } else if ch == delimiter {
                row.append(field)
                field = ""
            } else if ch.isNewline {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(ch)
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    public static func encode(_ rows: [[String]], delimiter: Character = ",", includeBOM: Bool = true) -> Data {
        let text = rows.map { row in
            row.map { quoteIfNeeded($0, delimiter: delimiter) }.joined(separator: String(delimiter))
        }.joined(separator: "\r\n") + "\r\n"
        return (includeBOM ? Data([0xEF, 0xBB, 0xBF]) : Data()) + Data(text.utf8)
    }

    private static func quoteIfNeeded(_ field: String, delimiter: Character) -> String {
        let needsQuotes = field.contains(delimiter) || field.contains("\"") || field.contains(where: \.isNewline)
            || field.first?.isWhitespace == true || field.last?.isWhitespace == true
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func detectDelimiter(_ chars: [Character]) -> Character {
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var inQuotes = false
        for ch in chars {
            if ch == "\"" { inQuotes.toggle() }
            if !inQuotes && ch.isNewline { break }
            if !inQuotes, counts[ch] != nil { counts[ch]! += 1 }
        }
        let best = counts.max { $0.value < $1.value }!
        return best.value > 0 ? best.key : ","
    }
}

extension CSV {
    /// 내보내는 텍스트가 엑셀에서 수식으로 실행되지 않게 한다(CSV injection 방지).
    public static func neutralizeFormula(_ text: String) -> String {
        guard let first = text.first else { return text }
        if "=+@\t\r".contains(first) { return "'" + text }
        if first == "-", DecimalText.decode(text) == nil { return "'" + text }
        return text
    }
}
