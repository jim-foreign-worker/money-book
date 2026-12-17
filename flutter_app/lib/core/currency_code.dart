/// ISO 4217 통화 코드(예: KRW, USD, VND). Swift `CurrencyCode` 이식.
class CurrencyCode implements Comparable<CurrencyCode> {
  const CurrencyCode._(this.code);

  final String code;

  /// 공백·소문자를 정리하고 영문 3글자가 아니면 null.
  static CurrencyCode? tryParse(String value) {
    final code = value.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) return null;
    return CurrencyCode._(code);
  }

  /// 표시할 때 쓰는 소수 자리수(ISO 4217 보조 단위). 계산은 반올림 없이, 표시할 때만 쓴다.
  /// IDR 은 ISO 로는 2자리지만 실제로 소수를 쓰지 않아(Rp25.000) 0으로 본다.
  int get minorUnits => _minorUnitOverrides[code] ?? 2;

  static const _minorUnitOverrides = {
    'KRW': 0, 'JPY': 0, 'VND': 0, 'IDR': 0, 'CLP': 0, 'ISK': 0, 'PYG': 0, 'UGX': 0, 'XAF': 0, 'XOF': 0,
    'BHD': 3, 'IQD': 3, 'JOD': 3, 'KWD': 3, 'LYD': 3, 'OMR': 3, 'TND': 3,
  };

  static const krw = CurrencyCode._('KRW');
  static const usd = CurrencyCode._('USD');
  static const eur = CurrencyCode._('EUR');
  static const jpy = CurrencyCode._('JPY');
  static const vnd = CurrencyCode._('VND');

  /// 통화 선택 화면의 기본 목록.
  static final common = [
    'KRW', 'USD', 'EUR', 'JPY', 'CNY', 'VND', 'GBP', 'AUD', 'CAD', 'SGD',
    'HKD', 'THB', 'TWD', 'PHP', 'IDR', 'MYR', 'CHF', 'NZD', 'RUB', 'TRY', 'BRL', 'MXN', 'KZT', 'UZS',
  ].map((c) => CurrencyCode._(c)).toList(growable: false);

  @override
  int compareTo(CurrencyCode other) => code.compareTo(other.code);

  @override
  bool operator ==(Object other) => other is CurrencyCode && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}
