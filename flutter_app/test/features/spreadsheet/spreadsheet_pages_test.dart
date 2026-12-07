import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/spreadsheet/csv.dart';
import 'package:money_book/core/spreadsheet/import_parser.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/spreadsheet/import_export_page.dart';
import 'package:money_book/features/spreadsheet/import_preview_page.dart';
import 'package:money_book/features/spreadsheet/merchant_rules_page.dart';
import 'package:money_book/features/spreadsheet/reconcile_page.dart';
import 'package:money_book/l10n/app_localizations.dart';
import 'package:money_book/services/spreadsheet_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
  }
}

void main() {
  late Directory dir;
  late LedgerRepository repo;

  Future<void> open(WidgetTester tester, Widget page, Size size) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('mb_sheet_ui');
      repo = await openRepository(directory: dir.path);
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [_AnyMaterial(), _AnyCupertino(), ...AppLocalizations.localizationsDelegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    tester.view.reset();
    await settle(tester, 3);
    await tester.runAsync(() async {
      // 구독이 남아 있으면 close() 가 끝나지 않을 수 있어 시간 제한을 둔다.
      await repo.db.close().timeout(const Duration(seconds: 3), onTimeout: () {});
      await dir.delete(recursive: true);
    });
  }

  for (final (label, size) in [('phone', const Size(375, 812)), ('desktop', const Size(1280, 800))]) {
    testWidgets('엑셀 화면 ($label)', (tester) async {
      await open(tester, const ImportExportPage(), size);
      expect(find.text('엑셀·CSV 파일 가져오기'), findsOneWidget);
      expect(find.text('아직 없습니다.'), findsOneWidget);
      await tester.tap(find.text('은행 명세서 대사'));
      await settle(tester);
      expect(find.text('명세서 파일 선택 (여러 개 가능)'), findsOneWidget);
      await tester.tap(find.text('가맹점 분류 사전'));
      await settle(tester);
      expect(find.byType(MerchantRulesPage), findsOneWidget);
      expect(find.text('MPGS BEGROUP'), findsOneWidget);
      await close(tester);
    });

    testWidgets('기간을 정해 내보내기 ($label)', (tester) async {
      await open(tester, const ImportExportPage(), size);
      expect(find.text('전체 거래 내보내기'), findsOneWidget);
      expect(find.byKey(const Key('export.range')), findsNothing);

      await tester.ensureVisible(find.text('기간 지정'));
      await tester.tap(find.text('기간 지정'));
      await settle(tester, 2);
      expect(find.byKey(const Key('export.range')), findsOneWidget);
      expect(find.text('선택한 기간 거래 내보내기'), findsOneWidget);
      // 처음은 이번 달.
      ChoiceChip chip(String label) => tester.widget(find.widgetWithText(ChoiceChip, label));
      expect(chip('이번 달').selected, isTrue);

      await tester.ensureVisible(find.text('지난달'));
      await tester.tap(find.text('지난달'));
      await settle(tester, 2);
      expect(chip('지난달').selected, isTrue);
      expect(chip('이번 달').selected, isFalse);

      await tester.ensureVisible(find.text('전체'));
      await tester.tap(find.text('전체'));
      await settle(tester, 2);
      expect(find.byKey(const Key('export.range')), findsNothing);
      expect(find.text('전체 거래 내보내기'), findsOneWidget);
      await close(tester);
    });

    testWidgets('미리보기 ($label)', (tester) async {
      const csv = '은행 거래내역\n거래일자,적요,출금,입금,계좌\n03/04/2025,김밥,12000,,현금\n05/04/2025,월급,,3000000,현금\n';
      final table = CSV.parse(csv);
      final pending = PendingImport(fileName: 'bank.csv', table: table, context: ImportContext(baseCurrency: CurrencyCode.krw));
      await open(tester, ImportPreviewPage(pending: pending), size);
      expect(find.text('2건 가져오기'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('날짜 순서'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('날짜 순서'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('2025-04-03'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('2025-04-03'), findsOneWidget);
      await close(tester);
    });

    testWidgets('대사 화면 ($label)', (tester) async {
      await open(tester, const ReconcilePage(), size);
      expect(find.text('계좌'), findsOneWidget);
      await close(tester);
    });
  }
}

/// 테스트 환경에서는 ko 용 Material·Cupertino 번역이 없을 수 있어 기본(영어) 것을 쓴다.
class _AnyMaterial extends LocalizationsDelegate<MaterialLocalizations> {
  const _AnyMaterial();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) => DefaultMaterialLocalizations.load(locale);
  @override
  bool shouldReload(_AnyMaterial old) => false;
}

class _AnyCupertino extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AnyCupertino();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) => DefaultCupertinoLocalizations.load(locale);
  @override
  bool shouldReload(_AnyCupertino old) => false;
}
