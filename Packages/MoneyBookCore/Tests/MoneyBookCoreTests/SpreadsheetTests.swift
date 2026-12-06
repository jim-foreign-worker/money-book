import Foundation
import Testing
@testable import MoneyBookCore

private func day(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }

@Suite struct CSVTests {
    @Test func quotedFields() {
        let rows = CSV.parse("a,\"b,c\",\"say \"\"hi\"\"\"\r\n1,\"line\nbreak\",3\n")
        #expect(rows == [["a", "b,c", "say \"hi\""], ["1", "line\nbreak", "3"]])
    }

    @Test func detectsDelimiter() {
        #expect(CSV.parse("a;b;c\n1;2;3") == [["a", "b", "c"], ["1", "2", "3"]])
        #expect(CSV.parse("a\tb\n1\t2") == [["a", "b"], ["1", "2"]])
    }

    @Test func encodeRoundTrip() {
        let rows = [["날짜", "내용"], ["2024-01-01", "커피, 빵"], ["2024-01-02", "\"따옴표\""]]
        let data = CSV.encode(rows)
        #expect(data.prefix(3) == Data([0xEF, 0xBB, 0xBF]))
        #expect(CSV.parse(CSV.decode(data)!) == rows)
    }

    @Test func decodesCP949() {
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        let data = "거래일자,금액\n2024-01-01,5000\n".data(using: encoding)!
        #expect(CSV.parse(CSV.decode(data)!) == [["거래일자", "금액"], ["2024-01-01", "5000"]])
    }

    @Test func neutralizesFormulas() {
        #expect(CSV.neutralizeFormula("=HYPERLINK(\"x\")") == "'=HYPERLINK(\"x\")")
        #expect(CSV.neutralizeFormula("@SUM") == "'@SUM")
        #expect(CSV.neutralizeFormula("-1000") == "-1000")
        #expect(CSV.neutralizeFormula("-cmd") == "'-cmd")
        #expect(CSV.neutralizeFormula("커피") == "커피")
    }
}

@Suite struct XLSXTests {
    @Test func writeThenRead() throws {
        let sheet = SheetData(name: "거래", rows: [
            [.text("날짜"), .text("금액"), .text("내용")],
            [.text("2024-01-01"), .number(12_000), .text("김밥 & <라면>")],
            [.text("2024-01-02"), .empty, .text("빈 칸 다음")],
        ])
        let sheets = try XLSXReader.read(XLSXWriter.write([sheet]))
        #expect(sheets.count == 1)
        #expect(sheets[0].name == "거래")
        #expect(sheets[0].rows == [
            ["날짜", "금액", "내용"],
            ["2024-01-01", "12000", "김밥 & <라면>"],
            ["2024-01-02", "", "빈 칸 다음"],
        ])
    }

    @Test func columnLetters() {
        #expect(XLSXColumn.letters(0) == "A")
        #expect(XLSXColumn.letters(25) == "Z")
        #expect(XLSXColumn.letters(26) == "AA")
        #expect(XLSXColumn.index(ofReference: "AB12") == 27)
    }

    @Test func zipRoundTrip() throws {
        var writer = ZipWriter()
        writer.add("a.txt", text: "hello")
        writer.add("dir/b.txt", text: "세계")
        let reader = try ZipReader(data: writer.finalize())
        #expect(try reader.data(for: "dir/b.txt") == Data("세계".utf8))
        #expect(try reader.data(for: "none") == nil)
    }

    @Test func rejectsNonZip() {
        #expect(throws: ZipError.notZip) { try ZipReader(data: Data("not a zip file at all, really".utf8)) }
    }

    /// 실제 엑셀처럼 deflate 압축·sharedStrings를 쓰는 파일을 시스템 zip으로 만들어 읽는다.
    @Test func readsDeflatedWorkbookWithSharedStrings() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let parts: [String: String] = [
            "[Content_Types].xml": #"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>"#,
            "_rels/.rels": #"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#,
            "xl/workbook.xml": #"<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="내역" sheetId="1" r:id="rId3"/></sheets></workbook>"#,
            "xl/_rels/workbook.xml.rels": #"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet1.xml"/><Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/></Relationships>"#,
            "xl/sharedStrings.xml": #"<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>날짜</t></si><si><r><t>금</t></r><r><t>액</t></r></si><si><t>점심</t><rPh><t>てん</t></rPh></si></sst>"#,
            "xl/worksheets/sheet1.xml": #"<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row><row r="3"><c r="A3"><v>45293</v></c><c r="C3" t="s"><v>2</v></c><c r="D3" t="b"><v>1</v></c></row></sheetData></worksheet>"#,
        ]
        for (path, content) in parts {
            let url = dir.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        let output = dir.appendingPathComponent("book.xlsx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = dir
        process.arguments = ["-q", "-r", "-9", output.path, "[Content_Types].xml", "_rels", "xl"]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)

        let sheets = try XLSXReader.read(Data(contentsOf: output))
        #expect(sheets.first?.name == "내역")
        #expect(sheets.first?.rows == [["날짜", "금액"], [], ["45293", "", "점심", "TRUE"]])
    }
}

@Suite struct DateCellTests {
    @Test(arguments: [
        ("2024-01-02", "2024-01-02"), ("2024/1/2", "2024-01-02"), ("2024.01.02", "2024-01-02"),
        ("20240102", "2024-01-02"), ("2024년 1월 2일", "2024-01-02"), ("2024-01-02 13:45:00", "2024-01-02"),
        ("2024-01-02T13:45:00+09:00", "2024-01-02"), ("45293", "2024-01-02"), ("45293.75", "2024-01-02"),
        ("02/01/2024", "2024-01-02"),
    ])
    func parses(input: String, expected: String) {
        #expect(DateCellParser.parse(input)?.iso == expected)
    }

    @Test func monthFirst() {
        #expect(DateCellParser.parse("01/02/2024", order: .monthFirst)?.iso == "2024-01-02")
    }

    @Test(arguments: ["", "어제", "2024-13-01", "1/2"])
    func rejects(input: String) {
        #expect(DateCellParser.parse(input) == nil)
    }
}

@Suite struct ImportParserTests {
    let header = ImportField.templateFields.map(\.title)
    let context = ImportContext(baseCurrency: .krw, accounts: ["월급통장": .krw, "달러 통장": .usd])

    func row(_ values: [ImportField: String]) -> [String] {
        ImportField.templateFields.map { values[$0] ?? "" }
    }

    @Test func detectsTemplateAndAliases() {
        let mapping = ColumnMapping.detect(header: ["거래일자", "적요", "거래금액", "비고", "결제수단"])
        #expect(mapping.columns == [.date: 0, .content: 1, .amount: 2, .memo: 3, .account: 4])
        #expect(ColumnMapping.detect(header: header).missingRequired.isEmpty)
    }

    @Test func validExpense() throws {
        let preview = ImportParser.preview(table: [header, row([
            .date: "2024-01-02", .kind: "지출", .amount: "12,000", .account: "월급통장",
            .category: "식비", .subcategory: "점심", .content: "김밥집", .tags: "회사, 동료",
        ])], context: context)
        let r = try #require(preview.rows.first)
        #expect(r.id == 2)
        #expect(r.issues.isEmpty)
        #expect(r.amount == 12_000)
        #expect(r.currency == .krw)
        #expect(r.tags == ["회사", "동료"])
        #expect(preview.importable.count == 1)
    }

    @Test func signDecidesKindWhenEmpty() {
        let preview = ImportParser.preview(table: [header,
            row([.date: "2024-01-02", .amount: "-5000", .account: "월급통장"]),
            row([.date: "2024-01-02", .amount: "5000", .account: "월급통장"]),
        ], context: context)
        #expect(preview.rows.map(\.kind) == [.expense, .income])
        #expect(preview.rows.map(\.amount) == [5000, 5000])
    }

    @Test func blockingErrors() {
        let preview = ImportParser.preview(table: [header,
            row([.date: "어제", .kind: "지출", .amount: "1000", .account: "월급통장"]),
            row([.date: "2024-01-02", .kind: "환불", .amount: "1000", .account: "월급통장"]),
            row([.date: "2024-01-02", .kind: "지출", .amount: "abc", .account: "월급통장"]),
            row([.date: "2024-01-02", .kind: "지출", .amount: "1000"]),
            row([.date: "2024-01-02", .kind: "지출", .amount: "10", .currency: "USD", .account: "월급통장"]),
        ], context: context)
        #expect(preview.errorCount == 5)
        #expect(preview.rows[0].issues == [.invalidDate("어제")])
        #expect(preview.rows[1].issues == [.unknownKind("환불")])
        #expect(preview.rows[2].issues == [.invalidAmount("abc")])
        #expect(preview.rows[3].issues == [.missingAccount])
        #expect(preview.rows[4].issues == [.currencyMismatch(account: "월급통장", accountCurrency: .krw, cell: .usd)])
    }

    @Test func blankRowsAreSkipped() {
        let preview = ImportParser.preview(table: [header, ["", " "], row([
            .date: "2024-01-02", .kind: "지출", .amount: "1", .account: "월급통장",
        ])], context: context)
        #expect(preview.rows.map(\.id) == [3])
    }

    @Test func newAccountsTakeCellCurrency() {
        let preview = ImportParser.preview(table: [header,
            row([.date: "2024-01-02", .kind: "지출", .amount: "100000", .currency: "VND", .account: "하노이 현금"]),
            row([.date: "2024-01-03", .kind: "지출", .amount: "50000", .account: "하노이 현금"]),
        ], context: context)
        #expect(preview.newAccounts == [NewAccount(name: "하노이 현금", currency: .vnd)])
        #expect(preview.rows.map(\.currency) == [.vnd, .vnd])
        #expect(preview.errorCount == 0)
        #expect(preview.rows[0].issues == [.newAccount("하노이 현금")])
    }

    @Test func crossCurrencyTransferNeedsIncomingAmount() {
        let preview = ImportParser.preview(table: [header,
            row([.date: "2024-01-02", .kind: "이체", .amount: "500,000", .account: "월급통장",
                 .counterAccount: "달러 통장", .incomingAmount: "340"]),
            row([.date: "2024-01-02", .kind: "이체", .amount: "500,000", .account: "월급통장", .counterAccount: "달러 통장"]),
            row([.date: "2024-01-02", .kind: "이체", .amount: "1", .account: "월급통장"]),
            row([.date: "2024-01-02", .kind: "이체", .amount: "1", .account: "월급통장", .counterAccount: " 월급통장 "]),
        ], context: context)
        #expect(preview.rows[0].issues.isEmpty)
        #expect(preview.rows[0].incomingAmount == 340)
        #expect(preview.rows[1].issues == [.missingIncomingAmount])
        #expect(preview.rows[2].issues == [.missingCounterAccount])
        #expect(preview.rows[3].issues == [.sameAccountTransfer])
    }

    @Test func duplicatesAreWarningsOnly() {
        let fingerprint = ImportFingerprint.make(day: day("2024-01-02"), kind: .expense, amount: 12_000,
                                                 currency: .krw, account: "월급통장", content: "김밥집")
        var ctx = context
        ctx.existingFingerprints = [fingerprint]
        let preview = ImportParser.preview(table: [header, row([
            .date: "2024-01-02", .kind: "지출", .amount: "12000", .account: " 월급통장", .content: "김밥집",
        ])], context: ctx)
        #expect(preview.rows[0].issues == [.duplicate])
        #expect(preview.duplicateCount == 1)
        #expect(preview.importable.count == 1)
    }
}

@Suite struct ExportBuilderTests {
    let krw = AccountRecord(name: "월급통장", currency: .krw)
    let usd = AccountRecord(name: "달러 통장", currency: .usd)
    let rates = ExchangeRateTable(rates: [
        ExchangeRate(day: LocalDay(iso: "2024-01-02")!, base: .usd, quote: .krw, rate: Decimal(string: "1312.345")!),
    ])

    var rows: [ExportRow] {
        [
            ExportRow(record: TransactionRecord(day: day("2024-01-03"), kind: .expense, amount: Decimal(string: "12.5")!,
                                                currency: .usd, accountID: usd.id, categoryName: "식비", content: "=cmd"),
                      accountName: usd.name, memo: "출장", tags: ["회사"]),
            ExportRow(record: TransactionRecord(day: day("2024-01-02"), kind: .transfer, amount: 500_000, currency: .krw,
                                                accountID: krw.id, counterAccountID: usd.id, incomingAmount: 380),
                      accountName: krw.name, counterAccountName: usd.name, counterCurrency: .usd),
            ExportRow(record: TransactionRecord(day: day("2023-12-01"), kind: .expense, amount: 1, currency: .usd,
                                                accountID: usd.id), accountName: usd.name),
        ]
    }

    @Test func conversionColumns() {
        let table = ExportBuilder.table(rows: rows, baseCurrency: .krw, rates: rates)
        #expect(table[0].map(\.plainText) == ExportBuilder.header)
        // 날짜 순 정렬: 2023-12-01(환율 없음), 2024-01-02(이체), 2024-01-03
        #expect(table[1][13] == .text("환율 없음"))
        #expect(table[2][6] == .number(380))
        #expect(table[3][13] == .number(16_404))  // 12.5 × 1312.345 = 16404.3125 → 원 단위
        #expect(table[3][14] == .number(Decimal(string: "1312.345")!))
        #expect(table[3][15] == .text("2024-01-02"))
        #expect(table[3][9] == .text("'=cmd"))
    }

    @Test func exportedFileImportsBack() throws {
        let data = ExportBuilder.xlsx(rows: rows, baseCurrency: .krw, rates: rates)
        let table = try XLSXReader.read(data)[0].rows
        let preview = ImportParser.preview(
            table: table, context: ImportContext(baseCurrency: .krw, accounts: [krw.name: .krw, usd.name: .usd]))
        #expect(preview.errorCount == 0)
        #expect(preview.rows.count == 3)
        #expect(preview.rows[1].kind == .transfer)
        #expect(preview.rows[1].incomingAmount == 380)
        #expect(preview.rows[2].amount == Decimal(string: "12.5"))
        #expect(preview.rows[2].memo == "출장")
    }

    @Test func templateIsImportable() throws {
        let table = try XLSXReader.read(ExportBuilder.templateXLSX())[0].rows
        let preview = ImportParser.preview(table: table, context: ImportContext(baseCurrency: .krw))
        #expect(preview.errorCount == 0)
        #expect(preview.rows.count == 3)
        #expect(Set(preview.newAccounts.map(\.name)) == ["신용카드", "월급통장", "달러 통장"])
        // 템플릿의 새 '달러 통장'은 통화를 모르므로 출금 계좌 통화(KRW)가 된다 → 입금액 불필요
        #expect(preview.rows[2].incomingAmount == nil)
    }

    @Test func csvExport() {
        let text = CSV.decode(ExportBuilder.csv(rows: rows, baseCurrency: .krw, rates: rates))!
        #expect(text.hasPrefix("날짜,구분,금액,통화"))
        #expect(text.contains("2024-01-03,지출,12.5,USD,달러 통장"))
    }
}

@Suite struct ColumnMappingTests {
    @Test func detectsHeaderBelowTitleRows() {
        let table = [
            ["입출금 거래내역"],
            ["조회기간", "2024-01-01 ~ 2024-01-31"],
            [],
            ["거래일자", "적요", "출금", "입금", "잔액"],
            ["2024-01-02", "커피", "4500", "", "100000"],
        ]
        #expect(ImportParser.detectHeaderRow(table) == 3)
        #expect(ImportParser.detectHeaderRow([["a", "b"], ["1", "2"]]) == 0)
    }

    @Test func assignMovesColumnBetweenFields() {
        var mapping = ColumnMapping(columns: [.date: 0, .content: 1])
        mapping.assign(.memo, to: 1)
        #expect(mapping.columns == [.date: 0, .memo: 1])
        #expect(mapping.field(forColumn: 1) == .memo)
        mapping.assign(.date, to: nil)
        #expect(mapping.columns == [.memo: 1])
        #expect(mapping.missingRequired == [.date, .amount, .account])
    }

    @Test func manualMappingWithNonTemplateHeader() {
        let table = [["일", "얼마", "어디서", "지갑"], ["2024-01-02", "4,500", "커피", "현금"]]
        var mapping = ColumnMapping.detect(header: table[0])
        #expect(mapping.columns.isEmpty)
        mapping.assign(.date, to: 0)
        mapping.assign(.amount, to: 1)
        mapping.assign(.content, to: 2)
        mapping.assign(.account, to: 3)
        let preview = ImportParser.preview(table: table, mapping: mapping,
                                           context: ImportContext(baseCurrency: .krw, accounts: ["현금": .krw]))
        #expect(preview.errorCount == 0)
        #expect(preview.rows.first?.kind == .income)  // 구분 열이 없으면 부호로 판단
        #expect(preview.rows.first?.content == "커피")
    }
}

@Suite struct SplitAmountTests {
    let context = ImportContext(baseCurrency: .krw, accounts: ["국민은행": .krw])
    let header = ["거래일시", "적요", "출금액", "입금액", "잔액", "계좌"]

    @Test func detectsSplitColumns() {
        let mapping = ColumnMapping.detect(header: header)
        #expect(mapping.columns[.withdrawal] == 2)
        #expect(mapping.columns[.deposit] == 3)
        #expect(mapping.columns[.amount] == nil)
        #expect(mapping.usesSplitAmount)
        #expect(mapping.missingRequired.isEmpty)
    }

    @Test func loneColumnIsNotTreatedAsSplit() {
        // '입금' 하나만 있으면 출금·입금 형식으로 보지 않는다.
        let mapping = ColumnMapping.detect(header: ["날짜", "금액", "입금", "계좌"])
        #expect(mapping.columns[.amount] == 1)
        #expect(mapping.columns[.deposit] == nil)
    }

    @Test func templateIncomingAmountIsNotDeposit() {
        let mapping = ColumnMapping.detect(header: ImportField.templateFields.map(\.title))
        #expect(mapping.columns[.incomingAmount] == 6)
        #expect(mapping.columns[.deposit] == nil)
        #expect(!mapping.usesSplitAmount)
    }

    @Test func mergesWithdrawalAndDeposit() {
        let preview = ImportParser.preview(table: [header,
            ["2026-11-02 09:12", "스타벅스", "4,500", "", "95,500", "국민은행"],
            ["2026-11-25 10:00", "급여", "0", "3,000,000", "3,095,500", "국민은행"],
            ["2026-11-26", "오류", "1,000", "2,000", "", "국민은행"],
            ["2026-11-27", "빈 금액", "", "", "", "국민은행"],
            ["2026-11-28", "글자", "abc", "", "", "국민은행"],
        ], context: context)
        #expect(preview.rows[0].kind == .expense)
        #expect(preview.rows[0].amount == 4_500)
        #expect(preview.rows[0].content == "스타벅스")
        #expect(preview.rows[1].kind == .income)
        #expect(preview.rows[1].amount == 3_000_000)
        #expect(preview.rows[2].issues == [.bothWithdrawalAndDeposit])
        #expect(preview.rows[3].issues == [.invalidAmount("")])
        #expect(preview.rows[4].issues == [.invalidAmount("abc")])
        #expect(preview.importable.count == 2)
    }

    @Test func kindColumnOverridesInferredKind() {
        let table = [["날짜", "구분", "출금", "입금", "계좌", "상대 계좌"],
                     ["2026-11-03", "이체", "100,000", "", "국민은행", "적금"]]
        let preview = ImportParser.preview(table: table, context: context)
        #expect(preview.rows[0].kind == .transfer)
        #expect(preview.rows[0].amount == 100_000)
        #expect(preview.rows[0].counterAccount == "적금")
    }

    @Test func amountAndSplitAreExclusive() {
        var mapping = ColumnMapping(columns: [.date: 0, .amount: 1, .account: 2])
        mapping.assign(.withdrawal, to: 3)
        #expect(mapping.columns[.amount] == nil)
        #expect(mapping.usesSplitAmount)
        mapping.assign(.deposit, to: 4)
        mapping.assign(.amount, to: 1)
        #expect(mapping.columns[.withdrawal] == nil && mapping.columns[.deposit] == nil)
        #expect(!mapping.usesSplitAmount)
    }

    @Test func onlyWithdrawalColumnIsEnough() {
        // 카드 명세서처럼 출금(결제) 열만 있는 경우.
        let mapping = ColumnMapping(columns: [.date: 0, .withdrawal: 1, .account: 2])
        #expect(mapping.missingRequired.isEmpty)
        let preview = ImportParser.preview(table: [["a", "b", "c"], ["2026-11-02", "12,000", "국민은행"]],
                                           mapping: mapping, context: context)
        #expect(preview.rows[0].kind == .expense)
        #expect(preview.rows[0].amount == 12_000)
    }
}
