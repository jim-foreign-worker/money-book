import 'package:url_launcher/url_launcher.dart';

/// 앱에서 여는 약관·방침 페이지.
enum LegalPage { privacy, terms }

/// 앱 언어에 맞는 약관·방침 주소. 번역이 없는 언어는 영어판을 연다.
/// - 처리방침은 모든 앱이 함께 쓰는 한 문서다(한국어·영어). 원본은 studio417-homepage 저장소에만 있다.
/// - 이용약관은 앱마다 따로 있고, 베트남어판은 moneybookplus.com 에 있다. 내용을 고칠 때는 website/src/legal 과
///   studio417-homepage 저장소의 moneybook/, ko/moneybook/ 을 함께 고친다.
Uri legalUrl(String languageCode, LegalPage page) => Uri.parse(switch ((page, languageCode)) {
      (LegalPage.privacy, 'ko') => 'https://studio417.com/ko/privacy/',
      (LegalPage.privacy, _) => 'https://studio417.com/privacy/',
      (LegalPage.terms, 'ko') => 'https://studio417.com/ko/moneybook/terms/',
      (LegalPage.terms, 'vi') => 'https://moneybookplus.com/vi/terms/',
      (LegalPage.terms, _) => 'https://studio417.com/moneybook/terms/',
    });

Future<bool> openLegal(String languageCode, LegalPage page) =>
    launchUrl(legalUrl(languageCode, page), mode: LaunchMode.externalApplication);
