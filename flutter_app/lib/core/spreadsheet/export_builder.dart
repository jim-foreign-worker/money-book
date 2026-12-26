import 'dart:typed_data';

import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../money.dart';
import '../rates/exchange_rate_table.dart';
import '../records.dart';
import 'csv.dart';
import 'import_parser.dart';
import 'xlsx.dart';

/// 내보낼 거래 한 건(이름까지 풀어 놓은 값).
class ExportRow {
  const ExportRow({
    required this.record,
    required this.accountName,
    this.counterAccountName,
    this.counterCurrency,
    this.memo = '',
    this.tags = const [],
    this.quotedRate,
    this.quotedRateUnit,
    this.isTransferFee = false,
    this.original,
    this.billingPending = false,
  });

  final TransactionRecord record;
  final String accountName;
  final String? counterAccountName;
  final CurrencyCode? counterCurrency;
  final String memo;
  final List<String> tags;

  /// 환전 이체의 은행 고시 환율(기록용): 1 [quotedRateUnit] = [quotedRate] (상대 통화).
  final Decimal? quotedRate;
  final CurrencyCode? quotedRateUnit;

  /// 이체에 딸린 수수료 지출인가.
  final bool isTransferFee;

  /// 해외 결제: 실제로 결제한 외화 금액과, 금액이 청구 전 예상인지.
  final Money? original;
  final bool billingPending;
}

/// 엑셀 다운로드(F14). 앞 12열은 업로드 템플릿과 같아서 내려받은 파일을 그대로 다시 올릴 수 있다.
/// 뒤에 환산 열(기준 통화, 환산 금액, 적용 환율, 환율 기준일)과 환전 기록 열(고시 환율, 고시 환율 단위, 이체 수수료),
/// 해외 결제 열(외화 결제액, 외화 통화, 청구 전)을 붙인다.
/// 뒤의 열은 다시 올릴 때 읽지 않는다(수수료 행은 보통 지출로 들어온다).
abstract final class ExportBuilder {
  static const conversionHeaders = ['기준 통화', '환산 금액', '적용 환율', '환율 기준일'];
  static const exchangeHeaders = ['고시 환율', '고시 환율 단위', '이체 수수료'];
  static const foreignHeaders = ['외화 결제액', '외화 통화', '청구 전'];

  static List<String> get header =>
      [...ImportField.templateFields.map((f) => f.title), ...conversionHeaders, ...exchangeHeaders, ...foreignHeaders];

  static List<List<SheetCell>> table({
    required List<ExportRow> rows,
    required CurrencyCode baseCurrency,
    required ExchangeRateTable rates,
  }) {
    final sorted = [...rows]..sort((a, b) {
        final byDay = a.record.day.compareTo(b.record.day);
        return byDay != 0 ? byDay : a.record.id.compareTo(b.record.id);
      });
    final table = <List<SheetCell>>[header.map(SheetCell.text).toList()];
    for (final row in sorted) {
      final r = row.record;
      final converted = rates.convert(Money(r.amount, r.currency), to: baseCurrency, on: r.day);
      final isCrossTransfer =
          r.kind == TransactionKind.transfer && row.counterCurrency != null && row.counterCurrency != r.currency;
      final publishedDay = converted?.applied.publishedDay;
      table.add([
        SheetCell.text(r.day.iso),
        SheetCell.text(r.kind.title),
        SheetCell.number(r.amount),
        SheetCell.text(r.currency.code),
        _text(row.accountName),
        _text(row.counterAccountName ?? ''),
        isCrossTransfer && r.incomingAmount != null ? SheetCell.number(r.incomingAmount!) : SheetCell.empty,
        _text(r.categoryName ?? ''),
        _text(r.subcategoryName ?? ''),
        _text(r.content),
        _text(row.memo),
        _text(row.tags.join(',')),
        SheetCell.text(baseCurrency.code),
        converted != null ? SheetCell.number(converted.converted.roundedForDisplay) : const SheetCell.text('환율 없음'),
        converted != null ? SheetCell.number(converted.applied.rate.round(scale: 8)) : SheetCell.empty,
        publishedDay != null ? SheetCell.text(publishedDay.iso) : SheetCell.empty,
        row.quotedRate != null ? SheetCell.number(row.quotedRate!) : SheetCell.empty,
        row.quotedRate != null && row.quotedRateUnit != null ? SheetCell.text(row.quotedRateUnit!.code) : SheetCell.empty,
        row.isTransferFee ? const SheetCell.text('예') : SheetCell.empty,
        row.original != null ? SheetCell.number(row.original!.amount) : SheetCell.empty,
        row.original != null ? SheetCell.text(row.original!.currency.code) : SheetCell.empty,
        row.billingPending ? const SheetCell.text('예') : SheetCell.empty,
      ]);
    }
    return table;
  }

  static Uint8List csv({
    required List<ExportRow> rows,
    required CurrencyCode baseCurrency,
    required ExchangeRateTable rates,
  }) =>
      CSV.encode(table(rows: rows, baseCurrency: baseCurrency, rates: rates)
          .map((row) => row.map((c) => c.plainText).toList())
          .toList());

  static Uint8List xlsx({
    required List<ExportRow> rows,
    required CurrencyCode baseCurrency,
    required ExchangeRateTable rates,
  }) =>
      XLSXWriter.write([SheetData(name: '거래', rows: table(rows: rows, baseCurrency: baseCurrency, rates: rates))]);

  /// 빈 업로드 템플릿(머리글 + 예시 3행).
  static Uint8List templateXLSX() {
    final header = ImportField.templateFields.map((f) => SheetCell.text(f.title)).toList();
    SheetCell t(String s) => SheetCell.text(s);
    SheetCell n(int v) => SheetCell.number(Decimal.fromInt(v));
    const e = SheetCell.empty;
    final examples = <List<SheetCell>>[
      [t('2025-01-05'), t('지출'), n(12000), t('KRW'), t('신용카드'), e, e, t('식비'), t('점심'), t('김밥집'), e, t('회사')],
      [t('2025-01-06'), t('수입'), n(3000000), t('KRW'), t('월급통장'), e, e, t('급여'), e, t('1월 급여'), e, e],
      [t('2025-01-07'), t('이체'), n(500000), t('KRW'), t('월급통장'), t('달러 통장'), n(340), e, e, t('환전'), e, e],
    ];
    return XLSXWriter.write([SheetData(name: '거래', rows: [header, ...examples])]);
  }

  static SheetCell _text(String value) => value.isEmpty ? SheetCell.empty : SheetCell.text(CSV.neutralizeFormula(value));
}
