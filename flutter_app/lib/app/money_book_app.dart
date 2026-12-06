import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'home_shell.dart';

class MoneyBookApp extends StatelessWidget {
  const MoneyBookApp({super.key});

  @override
  Widget build(BuildContext context) {
    final seed = Colors.teal;
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      // 생성된 목록에 Material·Cupertino·Widgets 기본 번역이 함께 들어 있다.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const HomeShell(),
    );
  }
}
