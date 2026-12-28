import 'package:url_launcher/url_launcher.dart';

/// 앱에서 여는 약관·방침 페이지.
enum LegalPage { privacy, terms }

/// 앱 언어에 맞는 약관·방침 주소. 한국어는 한국어판, 나머지 언어는 모두 영어판을 연다.
/// 처리방침은 머니북 것, 이용약관은 Studio417 의 모든 앱 공통이다. 원본은 studio417-homepage 저장소에만 있다.
Uri legalUrl(String languageCode, LegalPage page) => Uri.parse('https://studio417.com/${languageCode == 'ko' ? 'ko/' : ''}'
    '${switch (page) { LegalPage.privacy => 'moneybook/privacy/', LegalPage.terms => 'terms/' }}');

Future<bool> openLegal(String languageCode, LegalPage page) =>
    launchUrl(legalUrl(languageCode, page), mode: LaunchMode.externalApplication);
