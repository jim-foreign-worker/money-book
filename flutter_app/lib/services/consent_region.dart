/// 사용 통계를 보내기 전에 동의를 받아야 하는 곳인지. 위치 권한 없이 기기의 시간대와 지역 설정만 본다(밖으로 보내지 않는다).
///
/// EEA 는 ePrivacy 지침 5조 3항에 따라 동의가 필요하다. 영국·스위스에는 통계 예외나 거절 방식이 있지만 조건이 붙어 함께 묶는다.
/// 둘 중 하나라도 해당하면 동의를 받는다: 유럽에 사는 한국어 사용자는 시간대로, 시간대가 다른 해외 영토는 지역으로 걸린다.
/// 그래서 유럽 밖에서 묻는 일도 있다(유럽 지역 설정을 쓰는 기기, 유럽과 같은 서머타임을 쓰는 이웃 나라).
bool consentRegion(Iterable<String?> countries, {Duration Function(DateTime utc)? offsetAt, int? year}) {
  if (countries.any((c) => _countries.contains(c?.toUpperCase()))) return true;
  final offset = offsetAt ?? (utc) => utc.toLocal().timeZoneOffset;
  // EU 규칙의 서머타임: 3월 마지막 일요일 01:00 UTC 에 한 시간 앞당긴다. 유럽 시간대는 모두 이때 바뀐다.
  final march31 = DateTime.utc(year ?? DateTime.now().year, 3, 31, 1);
  final change = march31.subtract(Duration(days: march31.weekday % 7));
  final before = offset(change.subtract(const Duration(hours: 1))), after = offset(change.add(const Duration(hours: 1)));
  if (after - before == const Duration(hours: 1)) return true;
  // 아이슬란드는 서머타임 없이 늘 UTC+0 이다. 시간대를 모르는 기기도 UTC 로 나온다: 확실하지 않으니 동의를 받는다.
  return before == Duration.zero && after == Duration.zero;
}

const _countries = {
  // EU
  'AT', 'BE', 'BG', 'HR', 'CY', 'CZ', 'DK', 'EE', 'FI', 'FR', 'DE', 'GR', 'HU', 'IE', 'IT', 'LV', 'LT', 'LU', 'MT', 'NL',
  'PL', 'PT', 'RO', 'SK', 'SI', 'ES', 'SE',
  // EU 에 속하는 해외 영토 등(국가 코드가 따로 있다)
  'AX', 'GF', 'GP', 'MF', 'MQ', 'RE', 'YT', 'EA', 'IC',
  // EEA, 영국, 스위스
  'IS', 'LI', 'NO', 'GB', 'GG', 'GI', 'IM', 'JE', 'CH',
};
