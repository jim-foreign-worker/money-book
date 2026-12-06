import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_settings.dart';
import 'app/demo_seed.dart';
import 'app/money_book_app.dart';
import 'data/providers.dart';
import 'l10n/tr.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 첫 실행 기본 이름을 기기 언어로 만들려면 번역을 먼저 읽어야 한다.
  await Tr.load();
  final (repository, language, weekStart) = await (openRepository(), loadLanguage(), loadWeekStart()).wait;
  await seedDemoIfRequested(repository); // 디버그 빌드에서 예시 데이터를 요청했을 때만
  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      initialLanguageProvider.overrideWithValue(language),
      initialWeekStartProvider.overrideWithValue(weekStart),
    ],
    child: const MoneyBookApp(),
  ));
}
