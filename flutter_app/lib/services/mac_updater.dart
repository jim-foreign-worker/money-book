import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 홈페이지에서 받는 Mac 앱의 업데이트 확인(Sparkle, packages/mac_updater).
/// App Store·개발 빌드에서는 [enabled] 가 false 라 설정에 메뉴가 보이지 않는다.
class MacUpdater {
  MacUpdater._();

  static const _channel = MethodChannel('moneybook/updater');

  static Future<bool> enabled() async {
    if (kIsWeb || !Platform.isMacOS) return false;
    try {
      return await _channel.invokeMethod<bool>('enabled') ?? false;
    } on Object {
      return false;
    }
  }

  /// Sparkle 창을 띄워 바로 확인한다(새 버전이 있으면 설치까지 안내).
  static Future<void> check() => _channel.invokeMethod<void>('check');
}
