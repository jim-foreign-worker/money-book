import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:url_launcher/url_launcher.dart';

import 'analytics.dart' show appVersion;

/// 브라우저를 열지 못할 때 보여 주는 문의 메일.
const contactEmail = 'studio417developer@gmail.com';

/// 머니북 문의 페이지(앱마다 페이지가 따로 있다). 한국어는 한국어판, 나머지 언어는 영어판(고른 언어는 lang 으로 알린다).
/// 붙이는 값은 플랫폼·버전·언어 셋뿐이다. 이메일·계정 id·토큰·가계부 내용은 넣지 않는다(답장받을 메일은 양식에 직접 적는다).
Uri contactUrl(String languageCode, {required String platform, String version = appVersion}) => Uri.https(
      'studio417.com',
      languageCode == 'ko' ? '/ko/moneybook/contact/' : '/moneybook/contact/',
      {'platform': platform, 'v': version, 'lang': languageCode},
    );

@visibleForTesting
Future<bool> Function(Uri url) openContactUrl = (url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// 기본 브라우저로 문의 페이지를 연다. 열지 못하면 false.
Future<bool> openContact(String languageCode) async {
  try {
    return await openContactUrl(contactUrl(languageCode, platform: Platform.operatingSystem));
  } catch (_) {
    return false;
  }
}
