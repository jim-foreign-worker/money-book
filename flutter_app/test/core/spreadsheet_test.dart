import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/money.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/rates/exchange_rate_table.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/core/spreadsheet/csv.dart';
import 'package:money_book/core/spreadsheet/export_builder.dart';
import 'package:money_book/core/spreadsheet/import_parser.dart';
import 'package:money_book/core/spreadsheet/xlsx.dart';

LocalDay day(String iso) => LocalDay.tryParseIso(iso)!;
Decimal d(String s) => Decimal.parse(s);

const krw = CurrencyCode.krw;
const usd = CurrencyCode.usd;
const vnd = CurrencyCode.vnd;

void main() {
  group('CSV', () {
    test('quotedFields', () {
      final rows = CSV.parse('a,"b,c","say ""hi"""\r\n1,"line\nbreak",3\n');
      expect(rows, [
        ['a', 'b,c', 'say "hi"'],
        ['1', 'line\nbreak', '3'],
      ]);
    });

    test('detectsDelimiter', () {
      expect(CSV.parse('a;b;c\n1;2;3'), [
        ['a', 'b', 'c'],
        ['1', '2', '3'],
      ]);
      expect(CSV.parse('a\tb\n1\t2'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
    });

    test('encodeRoundTrip', () {
      final rows = [
        ['날짜', '내용'],
        ['2024-01-01', '커피, 빵'],
        ['2024-01-02', '"따옴표"'],
      ];
      final data = CSV.encode(rows);
      expect(data.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(CSV.parse(CSV.decode(data)!), rows);
    });

    test('decodesCP949', () {
      // "거래일자,금액\n2024-01-01,5000\n" 의 CP949 바이트.
      final data = [
        176, 197, 183, 161, 192, 207, 192, 218, 44, 177, 221, 190, 215, 10, //
        50, 48, 50, 52, 45, 48, 49, 45, 48, 49, 44, 53, 48, 48, 48, 10,
      ];
      expect(CSV.parse(CSV.decode(data)!), [
        ['거래일자', '금액'],
        ['2024-01-01', '5000'],
      ]);
    });

    test('decodesUTF16WithBOM', () {
      final units = '날짜,금액\n'.codeUnits;
      final le = [0xFF, 0xFE, for (final u in units) ...[u & 0xFF, u >> 8]];
      final be = [0xFE, 0xFF, for (final u in units) ...[u >> 8, u & 0xFF]];
      expect(CSV.decode(le), '날짜,금액\n');
      expect(CSV.decode(be), '날짜,금액\n');
    });

    test('neutralizesFormulas', () {
      expect(CSV.neutralizeFormula('=HYPERLINK("x")'), '\'=HYPERLINK("x")');
      expect(CSV.neutralizeFormula('@SUM'), "'@SUM");
      expect(CSV.neutralizeFormula('-1000'), '-1000');
      expect(CSV.neutralizeFormula('-cmd'), "'-cmd");
      expect(CSV.neutralizeFormula('커피'), '커피');
    });
  });

  group('XLSX', () {
    test('writeThenRead', () {
      final sheet = SheetData(name: '거래', rows: [
        [const SheetCell.text('날짜'), const SheetCell.text('금액'), const SheetCell.text('내용')],
        [const SheetCell.text('2024-01-01'), SheetCell.number(d('12000')), const SheetCell.text('김밥 & <라면>')],
        [const SheetCell.text('2024-01-02'), SheetCell.empty, const SheetCell.text('빈 칸 다음')],
      ]);
      final sheets = XLSXReader.read(XLSXWriter.write([sheet]));
      expect(sheets.length, 1);
      expect(sheets[0].name, '거래');
      expect(sheets[0].rows, [
        ['날짜', '금액', '내용'],
        ['2024-01-01', '12000', '김밥 & <라면>'],
        ['2024-01-02', '', '빈 칸 다음'],
      ]);
    });

    test('columnLetters', () {
      expect(XLSXColumn.letters(0), 'A');
      expect(XLSXColumn.letters(25), 'Z');
      expect(XLSXColumn.letters(26), 'AA');
      expect(XLSXColumn.indexOfReference('AB12'), 27);
    });

    // Swift의 ZipWriter/ZipReader는 package:archive로 대체했다. 같은 성질을 archive로 확인한다.
    test('zipRoundTrip', () {
      final archive = Archive()
        ..addFile(ArchiveFile.string('a.txt', 'hello'))
        ..addFile(ArchiveFile.bytes('dir/b.txt', utf8.encode('세계')));
      final reader = ZipDecoder().decodeBytes(ZipEncoder().encodeBytes(archive));
      expect(reader.findFile('dir/b.txt')!.readBytes(), utf8.encode('세계'));
      expect(reader.findFile('none'), isNull);
    });

    test('rejectsNonZip', () {
      expect(() => XLSXReader.read(utf8.encode('not a zip file at all, really')), throwsA(XLSXError.notZip));
    });

    /// 실제 엑셀처럼 deflate 압축·sharedStrings를 쓰는 파일을 만들어 읽는다.
    test('readsDeflatedWorkbookWithSharedStrings', () {
      const parts = <String, String>{
        '[Content_Types].xml':
            '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
        '_rels/.rels':
            '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
        'xl/workbook.xml':
            '<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="내역" sheetId="1" r:id="rId3"/></sheets></workbook>',
        'xl/_rels/workbook.xml.rels':
            '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet1.xml"/><Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/></Relationships>',
        'xl/sharedStrings.xml':
            '<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>날짜</t></si><si><r><t>금</t></r><r><t>액</t></r></si><si><t>점심</t><rPh><t>てん</t></rPh></si></sst>',
        'xl/worksheets/sheet1.xml':
            '<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row><row r="3"><c r="A3"><v>45293</v></c><c r="C3" t="s"><v>2</v></c><c r="D3" t="b"><v>1</v></c></row></sheetData></worksheet>',
      };
      final archive = Archive();
      parts.forEach((path, content) => archive.addFile(ArchiveFile.bytes(path, utf8.encode(content))));
      final bytes = ZipEncoder().encodeBytes(archive, level: DeflateLevel.bestCompression);
      // 실제로 deflate로 압축됐는지 확인.
      expect(ZipDecoder().decodeBytes(bytes).files.every((f) => f.compression == CompressionType.deflate), isTrue);

      final sheets = XLSXReader.read(bytes);
      expect(sheets.first.name, '내역');
      expect(sheets.first.rows, [
        ['날짜', '금액'],
        <String>[],
        ['45293', '', '점심', 'TRUE'],
      ]);
    });

    test('missingWorkbookPart', () {
      final archive = Archive()..addFile(ArchiveFile.string('a.txt', 'x'));
      expect(() => XLSXReader.read(ZipEncoder().encodeBytes(archive)),
          throwsA(const XLSXError.missingPart('xl/workbook.xml')));
    });
  });

  group('DateCell', () {
    const cases = [
      ('2024-01-02', '2024-01-02'), ('2024/1/2', '2024-01-02'), ('2024.01.02', '2024-01-02'),
      ('20240102', '2024-01-02'), ('2024년 1월 2일', '2024-01-02'), ('2024-01-02 13:45:00', '2024-01-02'),
      ('2024-01-02T13:45:00+09:00', '2024-01-02'), ('45293', '2024-01-02'), ('45293.75', '2024-01-02'),
      ('02/01/2024', '2024-01-02'),
    ];
    for (final (input, expected) in cases) {
      test('parses $input', () {
        expect(DateCellParser.parse(input)?.iso, expected);
      });
    }

    test('monthFirst', () {
      expect(DateCellParser.parse('01/02/2024', order: AmbiguousDateOrder.monthFirst)?.iso, '2024-01-02');
    });

    for (final input in ['', '어제', '2024-13-01', '1/2']) {
      test('rejects "$input"', () {
        expect(DateCellParser.parse(input), isNull);
      });
    }
  });

  group('ImportParser', () {
    final header = ImportField.templateFields.map((f) => f.title).toList();
    ImportContext context() => ImportContext(baseCurrency: krw, accounts: {'월급통장': krw, '달러 통장': usd});

    List<String> row(Map<ImportField, String> values) =>
        ImportField.templateFields.map((f) => values[f] ?? '').toList();

    test('detectsTemplateAndAliases', () {
      final mapping = ColumnMapping.detect(['거래일자', '적요', '거래금액', '비고', '결제수단']);
      expect(mapping.columns, {
        ImportField.date: 0, ImportField.content: 1, ImportField.amount: 2, ImportField.memo: 3, ImportField.account: 4,
      });
      expect(ColumnMapping.detect(header).missingRequired, isEmpty);
    });

    test('validExpense', () {
      final preview = ImportParser.preview(table: [
        header,
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '12,000',
          ImportField.account: '월급통장', ImportField.category: '식비', ImportField.subcategory: '점심',
          ImportField.content: '김밥집', ImportField.tags: '회사, 동료',
        }),
      ], context: context());
      final r = preview.rows.first;
      expect(r.id, 2);
      expect(r.issues, isEmpty);
      expect(r.amount, d('12000'));
      expect(r.currency, krw);
      expect(r.tags, ['회사', '동료']);
      expect(preview.importable.length, 1);
    });

    test('transferWrittenAsTransferExpenseUsesCategoryAsCounter', () {
      // 편한가계부 내보내기: 머리글이 다르고, 이체는 '이체지출'에 받는 계좌가 분류 칸에 있다.
      final header = ['날짜', '자산', '분류', '소분류', '내용', '금액(원)', '수입/지출', '태그', '메모', '금액', '화폐'];
      final preview = ImportParser.preview(table: [
        header,
        ['2024-01-02', '월급통장', '비상금 통장', '', '', '100000', '이체지출', '', '', '100000', 'KRW'],
        ['2024-01-03', '월급통장', '식비', '', '김밥집', '7000', '지출', '', '', '7000', 'KRW'],
      ], context: context());
      final t = preview.rows[0];
      expect(t.kind, TransactionKind.transfer);
      expect(t.counterAccount, '비상금 통장');
      expect(t.category, '');
      expect(t.amount, d('100000'));
      expect(preview.rows[1].category, '식비');
      expect(preview.errorCount, 0);
    });

    test('signDecidesKindWhenEmpty', () {
      final preview = ImportParser.preview(table: [
        header,
        row({ImportField.date: '2024-01-02', ImportField.amount: '-5000', ImportField.account: '월급통장'}),
        row({ImportField.date: '2024-01-02', ImportField.amount: '5000', ImportField.account: '월급통장'}),
      ], context: context());
      expect(preview.rows.map((r) => r.kind), [TransactionKind.expense, TransactionKind.income]);
      expect(preview.rows.map((r) => r.amount), [d('5000'), d('5000')]);
    });

    test('blockingErrors', () {
      final preview = ImportParser.preview(table: [
        header,
        row({ImportField.date: '어제', ImportField.kind: '지출', ImportField.amount: '1000', ImportField.account: '월급통장'}),
        row({ImportField.date: '2024-01-02', ImportField.kind: '환불', ImportField.amount: '1000', ImportField.account: '월급통장'}),
        row({ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: 'abc', ImportField.account: '월급통장'}),
        row({ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '1000'}),
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '10',
          ImportField.currency: 'USD', ImportField.account: '월급통장',
        }),
      ], context: context());
      expect(preview.errorCount, 5);
      expect(preview.rows[0].issues, [const ImportIssue.invalidDate('어제')]);
      expect(preview.rows[1].issues, [const ImportIssue.unknownKind('환불')]);
      expect(preview.rows[2].issues, [const ImportIssue.invalidAmount('abc')]);
      expect(preview.rows[3].issues, [ImportIssue.missingAccount]);
      expect(preview.rows[4].issues,
          [const ImportIssue.currencyMismatch(account: '월급통장', accountCurrency: krw, cell: usd)]);
    });

    test('blankRowsAreSkipped', () {
      final preview = ImportParser.preview(table: [
        header,
        ['', ' '],
        row({ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '1', ImportField.account: '월급통장'}),
      ], context: context());
      expect(preview.rows.map((r) => r.id), [3]);
    });

    test('newAccountsTakeCellCurrency', () {
      final preview = ImportParser.preview(table: [
        header,
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '100000',
          ImportField.currency: 'VND', ImportField.account: '하노이 현금',
        }),
        row({ImportField.date: '2024-01-03', ImportField.kind: '지출', ImportField.amount: '50000', ImportField.account: '하노이 현금'}),
      ], context: context());
      expect(preview.newAccounts, [const NewAccount(name: '하노이 현금', currency: vnd)]);
      expect(preview.rows.map((r) => r.currency), [vnd, vnd]);
      expect(preview.errorCount, 0);
      expect(preview.rows[0].issues, [const ImportIssue.newAccount('하노이 현금')]);
    });

    test('crossCurrencyTransferNeedsIncomingAmount', () {
      final preview = ImportParser.preview(table: [
        header,
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '이체', ImportField.amount: '500,000',
          ImportField.account: '월급통장', ImportField.counterAccount: '달러 통장', ImportField.incomingAmount: '340',
        }),
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '이체', ImportField.amount: '500,000',
          ImportField.account: '월급통장', ImportField.counterAccount: '달러 통장',
        }),
        row({ImportField.date: '2024-01-02', ImportField.kind: '이체', ImportField.amount: '1', ImportField.account: '월급통장'}),
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '이체', ImportField.amount: '1',
          ImportField.account: '월급통장', ImportField.counterAccount: ' 월급통장 ',
        }),
      ], context: context());
      expect(preview.rows[0].issues, isEmpty);
      expect(preview.rows[0].incomingAmount, d('340'));
      expect(preview.rows[1].issues, [ImportIssue.missingIncomingAmount]);
      expect(preview.rows[2].issues, [ImportIssue.missingCounterAccount]);
      expect(preview.rows[3].issues, [ImportIssue.sameAccountTransfer]);
    });

    test('duplicatesAreWarningsOnly', () {
      final fingerprint = ImportFingerprint.make(
          day: day('2024-01-02'), kind: TransactionKind.expense, amount: d('12000'),
          currency: krw, account: '월급통장', content: '김밥집');
      final ctx = context()..existingFingerprints = {fingerprint};
      final preview = ImportParser.preview(table: [
        header,
        row({
          ImportField.date: '2024-01-02', ImportField.kind: '지출', ImportField.amount: '12000',
          ImportField.account: ' 월급통장', ImportField.content: '김밥집',
        }),
      ], context: ctx);
      expect(preview.rows[0].issues, [ImportIssue.duplicate]);
      expect(preview.duplicateCount, 1);
      expect(preview.importable.length, 1);
    });
  });

  group('ExportBuilder', () {
    final krwAccount = AccountRecord(id: 'acc-krw', name: '월급통장', currency: krw);
    final usdAccount = AccountRecord(id: 'acc-usd', name: '달러 통장', currency: usd);
    ExchangeRateTable rates() => ExchangeRateTable(rates: [
          ExchangeRate(day: day('2024-01-02'), base: usd, quote: krw, rate: d('1312.345')),
        ]);

    List<ExportRow> rows() => [
          ExportRow(
            record: TransactionRecord(
                id: 'tx-1', day: day('2024-01-03'), kind: TransactionKind.expense, amount: d('12.5'),
                currency: usd, accountId: usdAccount.id, categoryName: '식비', content: '=cmd'),
            accountName: usdAccount.name, memo: '출장', tags: ['회사'],
          ),
          ExportRow(
            record: TransactionRecord(
                id: 'tx-2', day: day('2024-01-02'), kind: TransactionKind.transfer, amount: d('500000'),
                currency: krw, accountId: krwAccount.id, counterAccountId: usdAccount.id, incomingAmount: d('380')),
            accountName: krwAccount.name, counterAccountName: usdAccount.name, counterCurrency: usd,
            quotedRate: d('1315.5'), quotedRateUnit: usd,
          ),
          ExportRow(
            record: TransactionRecord(
                id: 'tx-3', day: day('2023-12-01'), kind: TransactionKind.expense, amount: d('1'),
                currency: usd, accountId: usdAccount.id),
            accountName: usdAccount.name, isTransferFee: true,
            original: Money(d('7.5'), krw), billingPending: true,
          ),
        ];

    test('conversionColumns', () {
      final table = ExportBuilder.table(rows: rows(), baseCurrency: krw, rates: rates());
      expect(table[0].map((c) => c.plainText).toList(), ExportBuilder.header);
      // 날짜 순 정렬: 2023-12-01(환율 없음), 2024-01-02(이체), 2024-01-03
      expect(table[1][13], const SheetCell.text('환율 없음'));
      expect(table[2][6], SheetCell.number(d('380')));
      expect(table[3][13], SheetCell.number(d('16404'))); // 12.5 × 1312.345 = 16404.3125 → 원 단위
      expect(table[3][14], SheetCell.number(d('1312.345')));
      expect(table[3][15], const SheetCell.text('2024-01-02'));
      expect(table[3][9], const SheetCell.text("'=cmd"));
      // 환전 기록: 이체의 고시 환율과 단위, 수수료 행 표시
      expect(table[2][16], SheetCell.number(d('1315.5')));
      expect(table[2][17], const SheetCell.text('USD'));
      expect(table[1][18], const SheetCell.text('예'));
      expect(table[3][16], SheetCell.empty);
      expect(table[3][18], SheetCell.empty);
      // 해외 결제: 외화 금액, 통화, 청구 전
      expect(table[1].sublist(19), [SheetCell.number(d('7.5')), const SheetCell.text('KRW'), const SheetCell.text('예')]);
      expect(table[3].sublist(19), [SheetCell.empty, SheetCell.empty, SheetCell.empty]);
    });

    test('exportedFileImportsBack', () {
      final data = ExportBuilder.xlsx(rows: rows(), baseCurrency: krw, rates: rates());
      final table = XLSXReader.read(data)[0].rows;
      final preview = ImportParser.preview(
          table: table,
          context: ImportContext(baseCurrency: krw, accounts: {krwAccount.name: krw, usdAccount.name: usd}));
      expect(preview.errorCount, 0);
      expect(preview.rows.length, 3);
      expect(preview.rows[1].kind, TransactionKind.transfer);
      expect(preview.rows[1].incomingAmount, d('380'));
      expect(preview.rows[2].amount, d('12.5'));
      expect(preview.rows[2].memo, '출장');
    });

    test('templateIsImportable', () {
      final table = XLSXReader.read(ExportBuilder.templateXLSX())[0].rows;
      final preview = ImportParser.preview(table: table, context: ImportContext(baseCurrency: krw));
      expect(preview.errorCount, 0);
      expect(preview.rows.length, 3);
      expect(preview.newAccounts.map((a) => a.name).toSet(), {'신용카드', '월급통장', '달러 통장'});
      // 템플릿의 새 '달러 통장'은 통화를 모르므로 출금 계좌 통화(KRW)가 된다 → 입금액 불필요
      expect(preview.rows[2].incomingAmount, isNull);
    });

    test('csvExport', () {
      final text = CSV.decode(ExportBuilder.csv(rows: rows(), baseCurrency: krw, rates: rates()))!;
      expect(text.startsWith('날짜,구분,금액,통화'), isTrue);
      expect(text.contains('2024-01-03,지출,12.5,USD,달러 통장'), isTrue);
    });
  });

  group('ColumnMapping', () {
    test('detectsHeaderBelowTitleRows', () {
      final table = [
        ['입출금 거래내역'],
        ['조회기간', '2024-01-01 ~ 2024-01-31'],
        <String>[],
        ['거래일자', '적요', '출금', '입금', '잔액'],
        ['2024-01-02', '커피', '4500', '', '100000'],
      ];
      expect(ImportParser.detectHeaderRow(table), 3);
      expect(
          ImportParser.detectHeaderRow([
            ['a', 'b'],
            ['1', '2'],
          ]),
          0);
    });

    test('assignMovesColumnBetweenFields', () {
      final mapping = ColumnMapping(columns: {ImportField.date: 0, ImportField.content: 1});
      mapping.assign(ImportField.memo, 1);
      expect(mapping.columns, {ImportField.date: 0, ImportField.memo: 1});
      expect(mapping.fieldForColumn(1), ImportField.memo);
      mapping.assign(ImportField.date, null);
      expect(mapping.columns, {ImportField.memo: 1});
      expect(mapping.missingRequired, [ImportField.date, ImportField.amount, ImportField.account]);
    });

    test('manualMappingWithNonTemplateHeader', () {
      final table = [
        ['일', '얼마', '어디서', '지갑'],
        ['2024-01-02', '4,500', '커피', '현금'],
      ];
      final mapping = ColumnMapping.detect(table[0]);
      expect(mapping.columns, isEmpty);
      mapping.assign(ImportField.date, 0);
      mapping.assign(ImportField.amount, 1);
      mapping.assign(ImportField.content, 2);
      mapping.assign(ImportField.account, 3);
      final preview = ImportParser.preview(
          table: table, mapping: mapping, context: ImportContext(baseCurrency: krw, accounts: {'현금': krw}));
      expect(preview.errorCount, 0);
      expect(preview.rows.first.kind, TransactionKind.income); // 구분 열이 없으면 부호로 판단
      expect(preview.rows.first.content, '커피');
    });
  });

  group('SplitAmount', () {
    ImportContext context() => ImportContext(baseCurrency: krw, accounts: {'국민은행': krw});
    const header = ['거래일시', '적요', '출금액', '입금액', '잔액', '계좌'];

    test('detectsSplitColumns', () {
      final mapping = ColumnMapping.detect(header);
      expect(mapping.columns[ImportField.withdrawal], 2);
      expect(mapping.columns[ImportField.deposit], 3);
      expect(mapping.columns[ImportField.amount], isNull);
      expect(mapping.usesSplitAmount, isTrue);
      expect(mapping.missingRequired, isEmpty);
    });

    test('loneColumnIsNotTreatedAsSplit', () {
      // '입금' 하나만 있으면 출금·입금 형식으로 보지 않는다.
      final mapping = ColumnMapping.detect(['날짜', '금액', '입금', '계좌']);
      expect(mapping.columns[ImportField.amount], 1);
      expect(mapping.columns[ImportField.deposit], isNull);
    });

    test('templateIncomingAmountIsNotDeposit', () {
      final mapping = ColumnMapping.detect(ImportField.templateFields.map((f) => f.title).toList());
      expect(mapping.columns[ImportField.incomingAmount], 6);
      expect(mapping.columns[ImportField.deposit], isNull);
      expect(mapping.usesSplitAmount, isFalse);
    });

    test('mergesWithdrawalAndDeposit', () {
      final preview = ImportParser.preview(table: [
        header,
        ['2026-11-02 09:12', '스타벅스', '4,500', '', '95,500', '국민은행'],
        ['2026-11-25 10:00', '급여', '0', '3,000,000', '3,095,500', '국민은행'],
        ['2026-11-26', '오류', '1,000', '2,000', '', '국민은행'],
        ['2026-11-27', '빈 금액', '', '', '', '국민은행'],
        ['2026-11-28', '글자', 'abc', '', '', '국민은행'],
      ], context: context());
      expect(preview.rows[0].kind, TransactionKind.expense);
      expect(preview.rows[0].amount, d('4500'));
      expect(preview.rows[0].content, '스타벅스');
      expect(preview.rows[1].kind, TransactionKind.income);
      expect(preview.rows[1].amount, d('3000000'));
      expect(preview.rows[2].issues, [ImportIssue.bothWithdrawalAndDeposit]);
      expect(preview.rows[3].issues, [const ImportIssue.invalidAmount('')]);
      expect(preview.rows[4].issues, [const ImportIssue.invalidAmount('abc')]);
      expect(preview.importable.length, 2);
    });

    test('kindColumnOverridesInferredKind', () {
      final table = [
        ['날짜', '구분', '출금', '입금', '계좌', '상대 계좌'],
        ['2026-11-03', '이체', '100,000', '', '국민은행', '적금'],
      ];
      final preview = ImportParser.preview(table: table, context: context());
      expect(preview.rows[0].kind, TransactionKind.transfer);
      expect(preview.rows[0].amount, d('100000'));
      expect(preview.rows[0].counterAccount, '적금');
    });

    test('amountAndSplitAreExclusive', () {
      final mapping = ColumnMapping(columns: {ImportField.date: 0, ImportField.amount: 1, ImportField.account: 2});
      mapping.assign(ImportField.withdrawal, 3);
      expect(mapping.columns[ImportField.amount], isNull);
      expect(mapping.usesSplitAmount, isTrue);
      mapping.assign(ImportField.deposit, 4);
      mapping.assign(ImportField.amount, 1);
      expect(mapping.columns[ImportField.withdrawal] == null && mapping.columns[ImportField.deposit] == null, isTrue);
      expect(mapping.usesSplitAmount, isFalse);
    });

    test('onlyWithdrawalColumnIsEnough', () {
      // 카드 명세서처럼 출금(결제) 열만 있는 경우.
      final mapping = ColumnMapping(columns: {ImportField.date: 0, ImportField.withdrawal: 1, ImportField.account: 2});
      expect(mapping.missingRequired, isEmpty);
      final preview = ImportParser.preview(table: [
        ['a', 'b', 'c'],
        ['2026-11-02', '12,000', '국민은행'],
      ], mapping: mapping, context: context());
      expect(preview.rows[0].kind, TransactionKind.expense);
      expect(preview.rows[0].amount, d('12000'));
    });
  });

  test('round trip: 여러 시트·특수 문자·제어 문자', () {
    final sheets = [
      SheetData(name: 'a/b:c*?[x]', rows: [
        [const SheetCell.text('머리'), const SheetCell.text('"따옴표" \'홑\' \u0001제어\t탭\n줄')],
        [SheetCell.number(d('-1234.5678')), SheetCell.empty, SheetCell.empty, const SheetCell.text('D열')],
      ]),
      SheetData(name: '', rows: [
        [for (var i = 0; i < 30; i++) SheetCell.text('c$i')],
      ], hasHeader: false),
    ];
    final read = XLSXReader.read(XLSXWriter.write(sheets));
    expect(read.map((s) => s.name), ['abcx', 'Sheet2']);
    expect(read[0].rows, [
      ['머리', '"따옴표" \'홑\' 제어\t탭\n줄'],
      ['-1234.5678', '', '', 'D열'],
    ]);
    expect(read[1].rows.single.length, 30);
    expect(read[1].rows.single.last, 'c29');
    expect(Uint8List.fromList(XLSXWriter.write(sheets)).sublist(0, 2), [0x50, 0x4B]);
  });
}
