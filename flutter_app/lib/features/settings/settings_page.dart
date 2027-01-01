import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../app/home_shell.dart' show isDesktop;
import '../../app/session.dart';
import '../../app/theme_color.dart';
import '../account/account_page.dart';
import '../account/rejected_uploads_page.dart';
import '../account/family_page.dart';
import '../account/login_page.dart';
import '../account/plus_page.dart';
import '../../core/week_start.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';
import '../../services/cloud_config.dart';
import '../../services/contact_link.dart';
import '../../services/install_source.dart';
import '../../services/mac_updater.dart';
import '../../ui/components.dart';
import '../spreadsheet/import_export_page.dart';
import 'budget_page.dart';
import 'categories_page.dart';
import 'message_automation_help_page.dart';
import 'received_messages_page.dart';
import 'recurring_page.dart';
import 'reset_ledger_page.dart';
import 'settings_common.dart';
import 'theme_color_page.dart';

/// 설정. Swift SettingsView 대응.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final household = ref.watch(householdProvider);
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '설정'))),
      body: SettingsBody(
        child: ListView(children: [
          SectionHeader(tr(context, '가계부')),
          _link(context, Icons.folder_outlined, '분류 관리', () => push(const CategoriesPage())),
          _link(context, Icons.repeat, '고정 지출·수입', () => push(const RecurringRulesPage())),
          _link(context, Icons.bar_chart_outlined, '예산', () => push(const BudgetPage())),
          _link(context, Icons.mark_chat_unread_outlined, '카드 문자 자동 입력', () => push(const MessageAutomationHelpPage())),
          _link(context, Icons.message_outlined, '받은 문자', () => push(const ReceivedMessagesPage())),
          // Swift 는 iPhone 에서만 여기 두었지만, Flutter 는 휴대폰·데스크톱 모두 설정에서도 연다.
          _link(context, Icons.table_chart_outlined, '엑셀 · 은행 명세서 대사', () => push(const ImportExportPage())),

          if (household.value case final h?) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CurrencyField(
                key: ValueKey(h.baseCurrency),
                label: tr(context, '기준 통화'),
                value: h.baseCurrency,
                onChanged: (c) => ref.read(repositoryProvider).setBaseCurrency(c),
              ),
            ),
            SectionFooter(tr(context, '통계와 총자산을 이 통화로 보여 줍니다. 바꿔도 거래 데이터는 그대로이고 환산만 다시 합니다.')),
          ],

          const _LanguageSection(),
          // 휴대폰부터 연다(2027-01-01 사용자 결정). PC 는 나중에.
          if (!isDesktop)
            ListTile(
              key: const ValueKey('settings.theme'),
              leading: const Icon(Icons.palette_outlined),
              title: Text(tr(context, '테마 색')),
              subtitle: Text(tr(context, ref.watch(themeColorProvider).title)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => push(const ThemeColorPage()),
            ),

          if (ref.watch(cloudProvider) == null) ...[
            SectionHeader(tr(context, '동기화')),
            ListTile(
              leading: const Icon(Icons.family_restroom),
              title: Text(tr(context, '가족과 함께 쓰기')),
              subtitle: Text(tr(context, '가족을 초대하고 공동·개인 계좌를 나눕니다')),
              trailing: Text(tr(context, '준비 중'), style: Theme.of(context).textTheme.bodySmall),
            ),
            SectionFooter(tr(context, '지금은 이 기기에만 저장됩니다. 가족과 함께 쓰기가 준비되면 로그인한 기기끼리 자동으로 동기화됩니다.')),
          ] else ...[
            SectionHeader(tr(context, '계정')),
            if (ref.watch(sessionProvider).user case final user?)
              ListTile(
                key: const ValueKey('settings.account'),
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(user.email.isEmpty ? tr(context, '계정') : user.email),
                subtitle: Text(tr(context, '로그아웃 · 계정 삭제 · 동기화 상태')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(const AccountPage()),
              ),
            if (ref.watch(sessionProvider).user != null) const RejectedUploadsTile()
            else
              ListTile(
                key: const ValueKey('settings.login'),
                leading: const Icon(Icons.login),
                title: Text(tr(context, '로그인')),
                subtitle: Text(tr(context, '여러 기기에서 같은 가계부를 쓰고 가족과 함께 씁니다')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(const LoginPage()),
              ),
            _link(context, Icons.family_restroom, '가족과 함께 쓰기', () => push(const FamilyPage())),
            // 첫 출시는 앱 안 구매 없이 낸다(2026-12-11): 구독 화면은 개발용 앱에서 시험할 때만 보인다.
            if (CloudConfig.isDev)
              _link(context, Icons.workspace_premium_outlined, '머니북 Plus', () => push(const PlusPage())),
            if (ref.watch(sessionProvider).user == null)
              SectionFooter(tr(context, '지금은 이 기기에만 저장됩니다. 로그인하면 지금까지의 기록을 계정에 올립니다.')),
          ],

          const _ContactTile(),
          if (CloudConfig.enabled) const _AnalyticsSwitch(),
          const _MacUpdateTile(),
          AboutListTile(
            icon: const Icon(Icons.info_outline),
            applicationName: tr(context, '머니북'),
            child: Text(tr(context, '앱 정보')),
          ),
          // 함께 쓰는 가계부는 주인만 초기화한다. 로그인 전에는 이 기기의 내 가계부다.
          if (ref.watch(cloudProvider) == null ||
              ref.watch(sessionProvider).user == null ||
              ref.watch(myRoleProvider).value == 'owner')
            ListTile(
              key: const ValueKey('settings.reset'),
              leading: Icon(Icons.restart_alt, color: Theme.of(context).colorScheme.error),
              title: Text(tr(context, '가계부 초기화'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => push(const ResetLedgerPage()),
            ),
        ]),
      ),
    );
  }

  Widget _link(BuildContext context, IconData icon, String key, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(tr(context, key)),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}

/// 문의하기: 기본 브라우저로 Studio417 문의 페이지를 연다.
/// 자녀 계정에는 메뉴 대신 안내만 둔다(만 14세 미만의 이메일을 받지 않는다). 역할을 알기 전에는 둘 다 보이지 않는다.
class _ContactTile extends ConsumerWidget {
  const _ContactTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(cloudProvider) != null && ref.watch(sessionProvider).user != null) {
      final role = ref.watch(myRoleProvider);
      if (role.value == null || role.isLoading) return const SizedBox.shrink(); // 가계부가 아직 다 내려오지 않았다
      if (role.value == 'child') {
        return SectionFooter(tr(context, '도움이 필요하면 부모님께 말해 주세요. 부모님이 대신 문의할 수 있어요.'));
      }
    }
    return ListTile(
      key: const ValueKey('settings.contact'),
      leading: const Icon(Icons.support_agent),
      title: Text(tr(context, '문의하기')),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _open(context),
    );
  }

  Future<void> _open(BuildContext context) async {
    Analytics.instance.featureUsed('contact');
    if (await openContact(Localizations.localeOf(context).languageCode) || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr(c, '브라우저를 열지 못했습니다')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(c, '아래 주소로 메일을 보내 주세요.')),
          const SizedBox(height: 8),
          const SelectableText(contactEmail),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '닫기')))],
      ),
    );
  }
}

/// 업데이트 확인(홈페이지에서 받은 Mac 앱에서만 보인다).
class _MacUpdateTile extends StatelessWidget {
  const _MacUpdateTile();

  static final _enabled = MacUpdater.enabled();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _enabled,
        builder: (context, snap) => snap.data != true
            ? const SizedBox.shrink()
            : ListTile(
                key: const ValueKey('settings.checkUpdate'),
                leading: const Icon(Icons.system_update_alt),
                title: Text(tr(context, '업데이트 확인')),
                onTap: MacUpdater.check,
              ),
      );
}

/// 언어 선택. Swift LanguageSection 대응. Flutter 는 바로 바뀌므로 '다시 시작' 안내는 없다.
class _LanguageSection extends ConsumerWidget {
  const _LanguageSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(languageProvider);
    String title(AppLanguage l) => l == AppLanguage.system ? tr(context, l.nativeTitle) : l.nativeTitle;
    final weekStart = ref.watch(weekStartProvider);
    final device = ref.watch(deviceLocaleProvider);
    String dayName(int weekday) => tr(context, weekday == DateTime.sunday ? '일요일' : (weekday == DateTime.saturday ? '토요일' : '월요일'));
    String weekStartTitle(WeekStart w) => switch (w) {
          // 자동이면 지금 무슨 요일이 되는지 함께 보여 준다.
          WeekStart.auto => tr(context, '자동 (%@)', [
              dayName(firstWeekdayFor(countryCode: device.countryCode, languageCode: device.languageCode)),
            ]),
          WeekStart.sunday => dayName(DateTime.sunday),
          WeekStart.monday => dayName(DateTime.monday),
        };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButtonFormField<AppLanguage>(
          key: ValueKey(language),
          initialValue: language,
          decoration: InputDecoration(
            labelText: tr(context, '언어 / Language'),
            prefixIcon: const Icon(Icons.language),
          ),
          items: [for (final l in AppLanguage.values) DropdownMenuItem(value: l, child: Text(title(l)))],
          onChanged: (l) {
            if (l != null) ref.read(languageProvider.notifier).set(l);
          },
        ),
      ),
      SectionFooter(tr(context, '분류 이름처럼 직접 입력한 글자는 바뀌지 않습니다.')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButtonFormField<WeekStart>(
          key: ValueKey(weekStart),
          initialValue: weekStart,
          decoration: InputDecoration(
            labelText: tr(context, '달력 시작 요일'),
            prefixIcon: const Icon(Icons.calendar_view_week_outlined),
          ),
          items: [for (final w in WeekStart.values) DropdownMenuItem(value: w, child: Text(weekStartTitle(w)))],
          onChanged: (w) {
            if (w != null) ref.read(weekStartProvider.notifier).set(w);
          },
        ),
      ),
      SectionFooter(tr(context, '자동은 기기의 지역 설정을 따릅니다. 한국·미국은 일요일, 베트남·영국은 월요일부터 시작합니다.')),
    ]);
  }
}

/// '사용 통계 보내기'(기본 켜짐). 끄면 모아 둔 것도 버린다.
class _AnalyticsSwitch extends StatefulWidget {
  const _AnalyticsSwitch();

  @override
  State<_AnalyticsSwitch> createState() => _AnalyticsSwitchState();
}

class _AnalyticsSwitchState extends State<_AnalyticsSwitch> {
  // 거래 화면의 동의 카드에서 답하면 여기도 바뀐다.
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Analytics.instance.askConsent,
        builder: (context, _, _) => SwitchListTile(
          key: const ValueKey('settings.analytics'),
          secondary: const Icon(Icons.insights_outlined),
          title: Text(tr(context, '사용 통계 보내기')),
          subtitle: Text(tr(context, '어떤 기능을 쓰는지만 보냅니다. 금액·메모·이메일은 보내지 않고, 내 계정과 잇지 않습니다.')),
          value: !Analytics.instance.off,
          onChanged: (on) async {
            await setAnalyticsConsent(on);
            if (mounted) setState(() {});
          },
        ),
      );
}
