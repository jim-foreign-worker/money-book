import 'package:url_launcher/url_launcher.dart';

/// 앱에서 여는 약관·방침 페이지.
enum LegalPage { privacy, terms }

/// 앱 언어에 맞는 약관·방침 주소. 한국어·영어는 회사 홈페이지(studio417.com), 베트남어는 그 번역본이 있는
/// moneybookplus.com 을 연다. 번역이 없는 언어는 영어판.
/// 문서 내용을 고칠 때는 website/src/legal 과 studio417-homepage 저장소의 moneybook/, ko/moneybook/ 을 함께 고친다.
Uri legalUrl(String languageCode, LegalPage page) => Uri.parse(switch (languageCode) {
      'ko' => 'https://studio417.com/ko/moneybook/${page.name}/',
      'vi' => 'https://moneybookplus.com/vi/${page.name}/',
      _ => 'https://studio417.com/moneybook/${page.name}/',
    });

Future<bool> openLegal(String languageCode, LegalPage page) =>
    launchUrl(legalUrl(languageCode, page), mode: LaunchMode.externalApplication);
