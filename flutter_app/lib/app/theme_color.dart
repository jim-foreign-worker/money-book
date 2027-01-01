import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱의 테마 색(설정 > 테마 색). 이 기기에만 저장한다.
///
/// 색은 모두 흰 글자·흰 바탕과 4.5:1 이상으로 구별되는 것만 둔다(단추 글자와 강조 글자에 함께 쓴다).
/// [name] 은 저장하는 값이라 바꾸지 않는다.
enum ThemeColor {
  teal('청록', Color(0xFF00796B)),
  orange('주황', Color(0xFFC04A00)),
  sky('하늘', Color(0xFF0277BD)),
  green('초록', Color(0xFF2E7D32)),
  pink('분홍', Color(0xFFD01F63)),
  blue('파랑', Color(0xFF1A56DB)),
  red('빨강', Color(0xFFC62828)),
  purple('보라', Color(0xFF7B3FC4)),
  navy('남색', Color(0xFF283593)),
  brown('갈색', Color(0xFF795548)),
  slate('회청색', Color(0xFF546E7A));

  const ThemeColor(this.title, this.color);

  /// 색 이름(tr 의 키).
  final String title;
  final Color color;

  static const storageKey = 'themeColor';

  static ThemeColor fromName(String? name) => ThemeColor.values.firstWhere((c) => c.name == name, orElse: () => teal);

  ThemeData theme(Brightness brightness) {
    // 기본색은 지금까지의 모습 그대로 둔다.
    if (this == teal) return ThemeData(colorSchemeSeed: Colors.teal, brightness: brightness, useMaterial3: true);
    final scheme = ColorScheme.fromSeed(seedColor: color, brightness: brightness);
    // 밝은 화면에서는 고른 색이 그대로 보이게 한다(만들어진 색은 흐려진다). 어두운 화면은 만들어진 밝은 색을 쓴다.
    return ThemeData(
      colorScheme: brightness == Brightness.light ? scheme.copyWith(primary: color, onPrimary: Colors.white, surfaceTint: color) : scheme,
      useMaterial3: true,
    );
  }
}

/// main() 에서 미리 읽어 override. 테스트는 기본값.
final initialThemeColorProvider = Provider<ThemeColor>((ref) => ThemeColor.teal);

class ThemeColorNotifier extends Notifier<ThemeColor> {
  @override
  ThemeColor build() => ref.watch(initialThemeColorProvider);

  Future<void> set(ThemeColor color) async {
    state = color;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(ThemeColor.storageKey, color.name);
  }
}

final themeColorProvider = NotifierProvider<ThemeColorNotifier, ThemeColor>(ThemeColorNotifier.new);
