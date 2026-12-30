import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/features/transactions/analytics_consent_card.dart';
import 'package:money_book/l10n/tr.dart';
import 'package:money_book/services/analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('12개 언어 모두 좁은 화면과 큰 글씨에서 넘치지 않고, 번역이 있다', (tester) async {
    await tester.runAsync(Tr.load);
    SharedPreferences.setMockInitialValues({});
    final a = Analytics.instance..resetForTest();
    addTearDown(a.resetForTest);
    a.configure(prefs: await SharedPreferences.getInstance(), send: (e) async => e.length, platform: 'test', consentNeeded: () => true);
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const langs = ['ko', 'en', 'vi', 'zh', 'ja', 'th', 'id', 'ru', 'es', 'pt', 'tr', 'fr'];
    for (final lang in langs) {
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(lang),
        child: MaterialApp(
          locale: Locale(lang),
          supportedLocales: [for (final l in langs) Locale(l)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (c) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: const Scaffold(body: SingleChildScrollView(child: AnalyticsConsentCard())),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: lang);
      expect(find.text('동의 안 함'), lang == 'ko' ? findsOneWidget : findsNothing, reason: lang);
      final no = find.byKey(const ValueKey('analyticsConsent.no')), yes = find.byKey(const ValueKey('analyticsConsent.yes'));
      expect(tester.getSize(no), tester.getSize(yes), reason: lang);
    }
  });
}
