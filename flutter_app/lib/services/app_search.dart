import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../l10n/tr.dart';

/// 기기 검색(iPhone·iPad·Mac 의 Spotlight)에서 앱 이름이 아닌 말("가계부", "용돈기입장")로도 머니북이 나오게 한다.
/// 앱이 스스로 등록하는 것이라 한 번은 열어 본 뒤부터 나온다. 거래 같은 개인 기록은 넣지 않는다.
/// Android·Windows 는 앱 이름으로만 찾아서 해당하는 기능이 없다.
abstract final class AppSearch {
  static const _channel = MethodChannel('moneybook/search');
  static String? _registered;

  static Future<void> register(String languageCode) async {
    if (kIsWeb || (defaultTargetPlatform != TargetPlatform.iOS && defaultTargetPlatform != TargetPlatform.macOS)) return;
    if (_registered == languageCode) return;
    _registered = languageCode;
    try {
      await _channel.invokeMethod<void>('register', {'keywords': keywords(languageCode)});
    } on PlatformException catch (e) {
      debugPrint('app search: ${e.code}');
    } on MissingPluginException {
      debugPrint('app search: unavailable');
    }
  }

  static List<String> keywords(String languageCode) =>
      Tr.translate(languageCode, '가계부, 용돈기입장, 지출 관리, 돈 관리, 예산, 자산').split(',').map((k) => k.trim()).toList();
}
