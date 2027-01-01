import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_settings.dart';
import 'app/demo_seed.dart';
import 'app/money_book_app.dart';
import 'app/session.dart';
import 'app/theme_color.dart';
import 'data/providers.dart';
import 'l10n/tr.dart';
import 'services/cloud.dart';
import 'services/analytics.dart';
import 'services/cloud_config.dart';
import 'services/consent_region.dart';
import 'services/install_source.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 첫 실행 기본 이름을 기기 언어로 만들려면 번역을 먼저 읽어야 한다.
  await Tr.load();
  final (db, language, weekStart, prefs) =
      await (openDatabase(), loadLanguage(), loadWeekStart(), SharedPreferences.getInstance()).wait;
  // 서버 주소가 빌드에 들어 있을 때만 로그인·동기화를 켠다(cloud_config.dart).
  final cloud = CloudConfig.enabled ? await SupabaseCloud.init() : null;
  // 사용 통계: 서버가 있는 빌드에서만(로그인하지 않아도 보낸다). 언어는 MoneyBookApp 이 맞춘다.
  // 유럽에서는 동의하기 전까지 아무것도 모으지 않는다(consent_region.dart).
  Analytics.instance.configure(
    prefs: prefs,
    send: cloud?.trackEvents,
    consentNeeded: () => consentRegion(WidgetsBinding.instance.platformDispatcher.locales.map((l) => l.countryCode)),
  );
  Analytics.instance.lang = (language.locale ?? WidgetsBinding.instance.platformDispatcher.locale).languageCode;
  startAnalytics();
  final deps = SessionDeps(db: db, cloud: cloud, prefs: prefs);
  final initial = await SessionController.start(deps);
  if (initial.repo case final repo?) await seedDemoIfRequested(repo); // 디버그 빌드에서 예시 데이터를 요청했을 때만

  final container = ProviderContainer(overrides: [
    sessionDepsProvider.overrideWithValue(deps),
    initialSessionProvider.overrideWithValue(initial),
    repositoryProvider.overrideWith((ref) => ref.watch(sessionProvider).repo ?? (throw StateError('가계부가 아직 없다'))),
    initialLanguageProvider.overrideWithValue(language),
    initialWeekStartProvider.overrideWithValue(weekStart),
    initialThemeColorProvider.overrideWithValue(ThemeColor.fromName(prefs.getString(ThemeColor.storageKey))),
  ]);
  // 로그인(메일 링크·Google·Apple 포함)·로그아웃을 세션에 알린다.
  cloud?.userChanges.listen((user) => unawaited(container.read(sessionProvider.notifier).authChanged(user)));
  runApp(UncontrolledProviderScope(container: container, child: const MoneyBookApp()));
  // 개발용 앱: 로그아웃 상태면 공용 테스트 계정으로 저절로 로그인한다(위 알림이 세션을 넘긴다).
  final devLogin = CloudConfig.devLogin;
  if (cloud != null && devLogin != null && cloud.currentUser == null) {
    unawaited(cloud.verifyEmailCode(devLogin.email, devLogin.code).catchError((Object e) {
      debugPrint('dev auto sign-in failed ${e.runtimeType}');
    }));
  }
}
