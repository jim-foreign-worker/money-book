/// 달력의 한 주를 무슨 요일로 시작할지. 값은 DateTime.weekday (1 = 월요일 … 7 = 일요일).
///
/// 지역(국가 코드)별 관례는 CLDR 의 firstDay 를 따른다. 표에 없는 지역은 월요일(국제 표준 ISO 8601).
/// 국가를 모르면 언어로 짐작한다(한국어·영어 → 일요일, 그 밖 → 월요일).
int firstWeekdayFor({String? countryCode, required String languageCode}) {
  final country = countryCode?.toUpperCase();
  if (country != null && country.isNotEmpty) {
    if (_sundayFirst.contains(country)) return DateTime.sunday;
    if (_saturdayFirst.contains(country)) return DateTime.saturday;
    return DateTime.monday;
  }
  return const {'ko', 'en', 'ja'}.contains(languageCode) ? DateTime.sunday : DateTime.monday;
}

/// 일요일에 주가 시작하는 지역 (CLDR supplemental weekData firstDay="sun").
const _sundayFirst = {
  'AG', 'AS', 'BD', 'BR', 'BS', 'BT', 'BW', 'BZ', 'CA', 'CO', 'DM', 'DO', 'ET', 'GT', 'GU', 'HK', 'HN', 'ID',
  'IL', 'IN', 'JM', 'JP', 'KE', 'KH', 'KR', 'LA', 'MH', 'MM', 'MO', 'MT', 'MX', 'MZ', 'NI', 'NP', 'PA', 'PE',
  'PH', 'PK', 'PR', 'PT', 'PY', 'SA', 'SG', 'SV', 'TH', 'TT', 'TW', 'UM', 'US', 'VE', 'VI', 'WS', 'YE', 'ZA', 'ZW',
};

/// 토요일에 주가 시작하는 지역 (CLDR firstDay="sat").
const _saturdayFirst = {'AE', 'AF', 'BH', 'DJ', 'DZ', 'EG', 'IQ', 'IR', 'JO', 'KW', 'LY', 'OM', 'QA', 'SD', 'SY'};

/// 한 달 달력에서 첫 날 앞에 비울 칸 수.
int leadingBlankDays({required int firstDayWeekday, required int firstWeekday}) =>
    (firstDayWeekday - firstWeekday + 7) % 7;

/// 달력 [column]번째 칸(0부터)의 요일.
int weekdayOfColumn(int column, int firstWeekday) => (firstWeekday - 1 + column) % 7 + 1;
