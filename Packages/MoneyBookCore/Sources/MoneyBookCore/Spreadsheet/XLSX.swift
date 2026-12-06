import Foundation

/// 내보낼 셀.
public enum SheetCell: Hashable, Sendable {
    case text(String)
    case number(Decimal)
    case empty

    /// CSV·미리보기용 문자열.
    public var plainText: String {
        switch self {
        case .text(let s): s
        case .number(let d): DecimalText.encode(d)
        case .empty: ""
        }
    }
}

public struct SheetData: Sendable {
    public var name: String
    public var rows: [[SheetCell]]
    /// 첫 행을 굵게 하고 고정한다.
    public var hasHeader: Bool

    public init(name: String, rows: [[SheetCell]], hasHeader: Bool = true) {
        self.name = name
        self.rows = rows
        self.hasHeader = hasHeader
    }
}

/// 읽어 온 시트. 셀 값은 모두 문자열(날짜 셀은 엑셀 일련번호 문자열로 온다).
public struct ReadSheet: Sendable {
    public let name: String
    public let rows: [[String]]
}

public enum XLSXError: Error, Equatable {
    case missingPart(String)
    case unreadableXML(String)
}

// MARK: - 쓰기

public enum XLSXWriter {
    public static func write(_ sheets: [SheetData]) -> Data {
        var zip = ZipWriter()
        let indices = Array(sheets.indices)

        zip.add("[Content_Types].xml", text: """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
            <Default Extension="xml" ContentType="application/xml"/>\
            <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\
            <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\
            \(indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0 + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined())\
            </Types>
            """)
        zip.add("_rels/.rels", text: """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
            </Relationships>
            """)
        zip.add("xl/workbook.xml", text: """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>\
            \(indices.map { "<sheet name=\"\(escape(sheetName(sheets[$0].name, index: $0)))\" sheetId=\"\($0 + 1)\" r:id=\"rId\($0 + 1)\"/>" }.joined())\
            </sheets></workbook>
            """)
        zip.add("xl/_rels/workbook.xml.rels", text: """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            \(indices.map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0 + 1).xml\"/>" }.joined())\
            <Relationship Id="rId\(sheets.count + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>\
            </Relationships>
            """)
        zip.add("xl/styles.xml", text: """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
            <fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>\
            <fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>\
            <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>\
            <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>\
            <cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>\
            <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>\
            </styleSheet>
            """)
        for index in indices {
            zip.add("xl/worksheets/sheet\(index + 1).xml", text: sheetXML(sheets[index]))
        }
        return zip.finalize()
    }

    private static func sheetXML(_ sheet: SheetData) -> String {
        var xml = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
            """
        if sheet.hasHeader {
            xml += #"<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>"#
        }
        xml += "<sheetData>"
        for (r, row) in sheet.rows.enumerated() {
            xml += "<row r=\"\(r + 1)\">"
            let style = sheet.hasHeader && r == 0 ? " s=\"1\"" : ""
            for (c, cell) in row.enumerated() {
                let ref = XLSXColumn.letters(c) + String(r + 1)
                switch cell {
                case .text(let text):
                    xml += "<c r=\"\(ref)\" t=\"inlineStr\"\(style)><is><t xml:space=\"preserve\">\(escape(text))</t></is></c>"
                case .number(let value):
                    xml += "<c r=\"\(ref)\"\(style)><v>\(DecimalText.encode(value))</v></c>"
                case .empty:
                    continue
                }
            }
            xml += "</row>"
        }
        return xml + "</sheetData></worksheet>"
    }

    static func sheetName(_ name: String, index: Int) -> String {
        let cleaned = String(name.filter { !"[]:*?/\\".contains($0) }.prefix(31))
        return cleaned.isEmpty ? "Sheet\(index + 1)" : cleaned
    }

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n", "\r": out.unicodeScalars.append(scalar)
            default:
                // XML 1.0에서 허용하지 않는 제어 문자는 버린다.
                if scalar.value >= 0x20 { out.unicodeScalars.append(scalar) }
            }
        }
        return out
    }
}

public enum XLSXColumn {
    /// 0 → "A", 26 → "AA".
    public static func letters(_ index: Int) -> String {
        var n = index + 1
        var result = ""
        while n > 0 {
            let r = (n - 1) % 26
            result = String(UnicodeScalar(UInt8(65 + r))) + result
            n = (n - 1) / 26
        }
        return result
    }

    /// "AB12" → 27 (0부터).
    static func index(ofReference ref: String) -> Int? {
        var n = 0
        var sawLetter = false
        for ch in ref.uppercased() {
            guard let ascii = ch.asciiValue, ch.isLetter else { break }
            n = n * 26 + Int(ascii - 64)
            sawLetter = true
        }
        return sawLetter ? n - 1 : nil
    }
}

// MARK: - 읽기

public enum XLSXReader {
    public static func read(_ data: Data) throws -> [ReadSheet] {
        let zip = try ZipReader(data: data)

        let rootRels = try zip.data(for: "_rels/.rels").map(RelationshipsParser.parse) ?? [:]
        let workbookPath = rootRels.values.first { $0.type.hasSuffix("/officeDocument") }
            .map { normalize($0.target, relativeTo: "") } ?? "xl/workbook.xml"
        let workbookDir = (workbookPath as NSString).deletingLastPathComponent

        guard let workbookData = try zip.data(for: workbookPath) else { throw XLSXError.missingPart(workbookPath) }
        let sheetRefs = try WorkbookParser.parse(workbookData)
        let relsPath = workbookDir + "/_rels/" + (workbookPath as NSString).lastPathComponent + ".rels"
        let rels = try zip.data(for: relsPath).map(RelationshipsParser.parse) ?? [:]

        var sharedStrings: [String] = []
        let sharedPath = rels.values.first { $0.type.hasSuffix("/sharedStrings") }
            .map { normalize($0.target, relativeTo: workbookDir) } ?? workbookDir + "/sharedStrings.xml"
        if let shared = try zip.data(for: sharedPath) {
            sharedStrings = try SharedStringsParser.parse(shared)
        }

        return try sheetRefs.compactMap { ref in
            guard let rel = rels[ref.relationshipID],
                  let sheetData = try zip.data(for: normalize(rel.target, relativeTo: workbookDir))
            else { return nil }
            return ReadSheet(name: ref.name, rows: try SheetParser.parse(sheetData, sharedStrings: sharedStrings))
        }
    }

    private static func normalize(_ target: String, relativeTo dir: String) -> String {
        if target.hasPrefix("/") { return String(target.dropFirst()) }
        var parts = dir.split(separator: "/").map(String.init)
        for part in target.split(separator: "/") {
            if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(String(part)) }
        }
        return parts.joined(separator: "/")
    }
}

private final class RelationshipsParser: NSObject, XMLParserDelegate {
    struct Relationship { let target: String; let type: String }
    var result: [String: Relationship] = [:]

    static func parse(_ data: Data) throws -> [String: Relationship] {
        let delegate = RelationshipsParser()
        try run(data, delegate, part: "rels")
        return delegate.result
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        guard localName(name) == "Relationship", let id = attributes["Id"], let target = attributes["Target"] else { return }
        result[id] = Relationship(target: target, type: attributes["Type"] ?? "")
    }
}

private final class WorkbookParser: NSObject, XMLParserDelegate {
    struct SheetRef { let name: String; let relationshipID: String }
    var sheets: [SheetRef] = []

    static func parse(_ data: Data) throws -> [SheetRef] {
        let delegate = WorkbookParser()
        try run(data, delegate, part: "workbook")
        return delegate.sheets
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        guard localName(name) == "sheet",
              let id = attributes.first(where: { $0.key == "r:id" || $0.key.hasSuffix(":id") })?.value
        else { return }
        sheets.append(SheetRef(name: attributes["name"] ?? "", relationshipID: id))
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inText = false
    private var phoneticDepth = 0

    static func parse(_ data: Data) throws -> [String] {
        let delegate = SharedStringsParser()
        try run(data, delegate, part: "sharedStrings")
        return delegate.strings
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        switch localName(name) {
        case "si": current = ""
        case "t": inText = true
        case "rPh": phoneticDepth += 1  // 일본어 후리가나 등 발음 표기는 건너뛴다
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText && phoneticDepth == 0 { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch localName(name) {
        case "si": strings.append(current)
        case "t": inText = false
        case "rPh": phoneticDepth -= 1
        default: break
        }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    private let sharedStrings: [String]
    private var cells: [Int: [Int: String]] = [:]
    private var rowIndex = -1
    private var columnIndex = -1
    private var cellType = ""
    private var value = ""
    private var capturing = false

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    static func parse(_ data: Data, sharedStrings: [String]) throws -> [[String]] {
        let delegate = SheetParser(sharedStrings: sharedStrings)
        try run(data, delegate, part: "worksheet")
        guard let lastRow = delegate.cells.keys.max() else { return [] }
        return (0...lastRow).map { r in
            guard let row = delegate.cells[r], let lastColumn = row.keys.max() else { return [] }
            return (0...lastColumn).map { row[$0] ?? "" }
        }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        switch localName(name) {
        case "row":
            rowIndex = attributes["r"].flatMap(Int.init).map { $0 - 1 } ?? rowIndex + 1
            columnIndex = -1
        case "c":
            columnIndex = attributes["r"].flatMap(XLSXColumn.index(ofReference:)) ?? columnIndex + 1
            cellType = attributes["t"] ?? "n"
            value = ""
        case "v", "t":
            capturing = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturing { value += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch localName(name) {
        case "v", "t":
            capturing = false
        case "c":
            let resolved: String
            switch cellType {
            case "s": resolved = Int(value).flatMap { sharedStrings.indices.contains($0) ? sharedStrings[$0] : nil } ?? ""
            case "b": resolved = value == "1" ? "TRUE" : "FALSE"
            default: resolved = value
            }
            if !resolved.isEmpty, rowIndex >= 0, columnIndex >= 0 {
                cells[rowIndex, default: [:]][columnIndex] = resolved
            }
        default:
            break
        }
    }
}

private func localName(_ name: String) -> String {
    name.split(separator: ":").last.map(String.init) ?? name
}

private func run(_ data: Data, _ delegate: XMLParserDelegate, part: String) throws {
    let parser = XMLParser(data: data)
    parser.delegate = delegate
    parser.shouldResolveExternalEntities = false
    guard parser.parse() else { throw XLSXError.unreadableXML(part) }
}
