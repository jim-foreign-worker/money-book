import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/cloud_config.dart';
import 'app_settings.dart';
import '../features/account/account_page.dart';
import '../features/account/login_page.dart';
import 'home_shell.dart';
import 'plus.dart';
import '../services/analytics.dart';
import '../services/app_search.dart';
import 'session.dart';
import 'update_gate.dart';

class MoneyBookApp extends ConsumerWidget {
  const MoneyBookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(emailLanguageSyncProvider);
    ref.watch(billingAccountSyncProvider);
    final Locale shownLocale = ref.watch(languageProvider).locale ?? ref.watch(deviceLocaleProvider);
    Analytics.instance.lang = shownLocale.languageCode;
    AppSearch.register(shownLocale.languageCode); // 언어가 바뀔 때만 다시 등록한다
    final seed = Colors.teal;
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      locale: ref.watch(languageProvider).locale,
      // material_ui 위젯은 material_ui 의 번역 형식을 찾는다. 생성된 목록(flutter_localizations)의
      // 것은 형식이 달라 한국어·베트남어에서 날짜 선택기 등이 번역을 못 찾으므로 직접 넣는다.
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      // 개발용 앱은 운영 앱과 헷갈리지 않게 모든 화면 모서리에 DEV 띠를 붙인다.
      // 새 버전 안내(UpdateGate)는 로그인 화면을 포함한 모든 화면 위에 뜬다.
      builder: (context, child) {
        final gate = UpdateGate(child: child!);
        return CloudConfig.isDev ? Banner(message: 'DEV', location: BannerLocation.topEnd, child: gate) : gate;
      },
      home: const SessionGate(),
    );
  }
}

/// 로그인 단계에 맞는 첫 화면.
class SessionGate extends ConsumerWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(sessionProvider.select((s) => s.phase))) {
        SessionPhase.login => const LoginPage(firstRun: true),
        SessionPhase.syncing => const SyncingPage(),
        SessionPhase.chooseMerge => const MergeChoicePage(),
        SessionPhase.ready => const HomeShell(),
      };
}
