import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/local_day.dart';
import '../core/money.dart';
import '../data/card_bills.dart';
import '../data/ledger_snapshot.dart';
import '../data/providers.dart';
import '../features/accounts/accounts_page.dart';
import '../features/rates/exchange_rates_page.dart';
import '../features/settings/settings_page.dart';
import '../features/spreadsheet/import_export_page.dart';
import '../features/statistics/statistics_page.dart';
import '../features/transactions/ledger_tabs.dart' show LedgerTab;
import '../features/transactions/transaction_editor.dart';
import '../features/transactions/transactions_page.dart';
import '../l10n/tr.dart';
import '../services/rate_sync.dart';
import '../services/ads.dart';
import '../services/house_ads.dart';
import '../services/analytics.dart';
import '../services/shortfall_notifications.dart';
import '../ui/ad_banner.dart';
import '../ui/house_ad_banner.dart';
import '../ui/components.dart';
import 'session.dart';

/// 테스트는 Mac 에서 돌므로 휴대폰 화면을 시험할 때 바꾼다.
@visibleForTesting
bool? debugIsDesktop;

/// 데스크톱(Mac·Windows)에는 엑셀 탭을 따로 둔다. 휴대폰은 설정 안에서 연다(Swift 와 같음).
bool get isDesktop => debugIsDesktop ?? !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

/// 하단 탭(휴대폰) / 왼쪽 레일(태블릿·Mac·Windows). 폭 기준으로 자동 전환.
/// Swift RootView 대응: 시작·복귀 때 고정 거래를 채우고 하루 한 번 환율을 받는다.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  bool _running = false;
  Timer? _alertTimer;

  /// 내 역할(자녀인지)을 알았다: 그 뒤에야 사용 통계를 보낸다(자녀 계정은 보내지 않는다).
  bool _roleKnown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startupTasks());
    // 밤에 미뤄 둔 잔액 부족 알림은 아침에 앱이 켜져 있으면 띄운다.
    // 날이 바뀌면 오늘을 바꿔 결제일 7일 안에 새로 든 대금도 알아챈다.
    _alertTimer = Timer.periodic(const Duration(hours: 1), (_) => _refreshToday());
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifyShortfalls());
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_startupTasks());
      _refreshToday();
      ref.invalidate(noAdsProvider);
      if (_roleKnown) Analytics.instance.appOpened();
    }
  }

  void _select(int i, Widget page) {
    FocusManager.instance.primaryFocus?.unfocus(); // 입력 탭의 키보드가 다른 탭까지 따라오지 않게
    setState(() => _index = i);
    // 탭 화면은 시작할 때 한꺼번에 만들어지므로 눌렀을 때 센다.
    if (page is StatisticsPage) Analytics.instance.featureUsed('statistics');
    if (page is ExchangeRatesPage) Analytics.instance.featureUsed('rates');
  }

  /// 오늘이 바뀌었으면 잔액 부족 목록이 다시 계산되고(listen 이 알림을 맞춘다), 아니면 미뤄 둔 알림만 다시 본다.
  void _refreshToday() {
    if (!mounted) return;
    final before = ref.read(todayProvider);
    ref.read(todayProvider.notifier).refresh();
    if (ref.read(todayProvider) == before) _notifyShortfalls();
  }

  /// 결제 계좌 잔액 부족을 휴대폰 알림으로(카드·결제일마다 한 번, 9~21시). 채우면 알림을 거둔다.
  void _notifyShortfalls([List<CardBillOutlook>? bills]) {
    if (!mounted || !ShortfallNotifications.supported) return;
    final current = bills ?? ref.read(cardShortfallsProvider);
    if (current == null) return;
    final householdId = ref.read(repositoryProvider).householdId;
    final context = this.context;
    final alerts = [
      for (final b in current)
        ShortfallAlert(
          key: shortfallAlertKey(householdId, b.card.id, b.statement.payDate.dayNumber),
          title: tr(context, '%@ 결제 계좌 잔액 부족', [b.card.name]),
          body: tr(context, '%@ %@ 결제 예정 · %@ 잔액이 %@ 모자랍니다', [
            dayTitle(context, b.statement.payDate),
            formatMoney(context, Money(b.amount, b.card.currency)),
            b.payment!.name,
            formatMoney(context, Money(b.shortfall!, b.payment!.currency)),
          ]),
        ),
    ];
    unawaited(ShortfallNotifications.instance.sync(householdId, alerts, channelName: tr(context, '카드 대금 잔액 부족')));
  }

  Future<void> _startupTasks() async {
    if (_running) return;
    _running = true;
    try {
      final repo = ref.read(repositoryProvider);
      await generateDueRecurring(repo);
      await generateCardPayments(repo);
      await repo.purgeResetBackups();
      final prefs = await SharedPreferences.getInstance();
      final today = LocalDay.today().dayNumber;
      if (prefs.getInt('lastRateSyncDay') != today) {
        await syncRatesIfDue(repo);
        await prefs.setInt('lastRateSyncDay', today);
      }
    } catch (_) {
      // 네트워크 실패 등은 다음 실행 때 다시 한다.
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <(IconData, IconData, String, Widget)>[
      // Mac·Windows: 거래는 일일·월별만, 달력은 왼쪽 메뉴의 따로 된 화면(아래에 월 요약).
      if (isDesktop) ...[
        (Icons.list_alt_outlined, Icons.list_alt, tr(context, '거래'),
            const TransactionsPage(tabs: [LedgerTab.daily, LedgerTab.monthly])),
        (Icons.calendar_month_outlined, Icons.calendar_month, tr(context, '달력'),
            const TransactionsPage(tabs: [LedgerTab.calendar])),
      ] else ...[
        // 휴대폰은 열자마자 적을 수 있게 입력이 첫 화면이다. 가계부를 바꾸면 적던 것을 버리고 새로 시작한다.
        (Icons.edit_outlined, Icons.edit, tr(context, '입력'),
            TransactionEditorPage.tab(key: ValueKey('entry.${ref.watch(repositoryProvider).householdId}'))),
        (Icons.list_alt_outlined, Icons.list_alt, tr(context, '거래'), const TransactionsPage()),
      ],
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, tr(context, '자산'), const AccountsPage()),
      (Icons.pie_chart_outline, Icons.pie_chart, tr(context, '통계'), const StatisticsPage()),
      (Icons.currency_exchange_outlined, Icons.currency_exchange, tr(context, '환율'), const ExchangeRatesPage()),
      if (isDesktop) (Icons.table_chart_outlined, Icons.table_chart, tr(context, '엑셀'), const ImportExportPage()),
      (Icons.settings_outlined, Icons.settings, tr(context, '설정'), const SettingsPage()),
    ];
    final index = _index.clamp(0, pages.length - 1);
    // 서버가 받지 않은 변경이 있으면 설정 탭에 점을 찍는다(입력한 것이 말없이 사라진 것처럼 보이지 않게).
    final alert = (ref.watch(rejectedUploadsProvider).value?.isNotEmpty ?? false);
    // 카드 대금보다 결제 계좌 잔액이 적으면 자산 탭에 점을 찍는다.
    final shortfall = ref.watch(cardShortfallProvider);
    ref.listen(cardShortfallsProvider, (_, bills) => _notifyShortfalls(bills));
    bool dot(Widget page) => page is SettingsPage ? alert : page is AccountsPage && shortfall;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final stack = IndexedStack(index: index, children: [for (final p in pages) p.$4]);
    // 자녀 화면에는 부모님이 볼 수 있다는 것을 항상 보여 준다(몰래 보는 기능이 아니라 함께 보는 기능).
    final role = ref.watch(myRoleProvider);
    final isChild = role.value == 'child';
    // 다시 불러오는 중(가계부를 바꾼 직후 등)에는 지난 역할이 남아 있으니 확정된 값만 본다.
    final roleSettled = role.hasValue && !role.isLoading;
    if (roleSettled && !_roleKnown) {
      _roleKnown = true;
      Analytics.instance.child = isChild;
      Analytics.instance.release();
      Analytics.instance.trackOnce('home_ready', {'signed_in': ref.read(sessionProvider).user == null ? 'no' : 'yes'});
      Analytics.instance.appOpened();
    } else if (roleSettled) {
      Analytics.instance.child = isChild;
      Analytics.instance.release();
    }
    final body = isChild ? Column(children: [const _ParentsCanSeeBanner(), Expanded(child: stack)]) : stack;
    // 광고: 모든 탭 아래(휴대폰은 하단 탭 바로 위). 자녀 화면·광고 없음 계정에는 없다.
    // 휴대폰은 AdMob, PC(Mac·Windows)는 자체 광고 칸(HouseAdBanner, 내용은 홈페이지 ads/house.json).
    final unit = AdsConfig.bannerUnit;
    final noAds = ref.watch(noAdsProvider).value;
    final ad = shouldShowAds(
      platformSupported: AdsConfig.platformSupported,
      bannerUnit: unit,
      isChild: isChild,
      noAds: noAds,
    )
        ? AdBanner(unitId: unit!)
        // 광고 없음 여부·역할을 아직 모르면 자리만 먼저 잡는다(뒤늦게 광고가 끼어들어 입력줄이 밀리지 않게).
        // 알고 보니 광고가 없는 계정이면 자리가 사라질 뿐(아래로 내려가는 쪽이라 광고를 잘못 누를 일은 없다).
        : (noAds == null || !role.hasValue) && AdsConfig.platformSupported && unit != null && !isChild
            ? AdBanner.placeholder(context)
            : HouseAds.platformSupported && !isChild && roleSettled
                ? (noAds == false ? const HouseAdBanner() : noAds == null ? AdBanner.placeholder(context) : null)
                : null;

    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: index,
            onDestinationSelected: (i) => _select(i, pages[i].$4),
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final (icon, selected, label, page) in pages)
                NavigationRailDestination(icon: _badged(icon, dot(page)), selectedIcon: _badged(selected, dot(page)), label: Text(label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: ad == null ? body : Column(children: [Expanded(child: body), SafeArea(top: false, child: ad)])),
        ]),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: _withAd(ad, FittedTabLabels(
        labels: [for (final p in pages) p.$3],
        child: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => _select(i, pages[i].$4),
        destinations: [
          for (final (icon, selected, label, page) in pages)
            NavigationDestination(icon: _badged(icon, dot(page)), selectedIcon: _badged(selected, dot(page)), label: label),
        ],
      ))),
    );
  }
}

/// 아래 탭 이름이 칸보다 길어 두 줄로 갈라지지 않게, 가장 긴 이름이 한 줄에 들어갈 만큼만 글자를 키운다.
class FittedTabLabels extends StatelessWidget {
  const FittedTabLabels({super.key, required this.labels, required this.child});

  final List<String> labels;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600);
    var longest = 1.0;
    for (final label in labels) {
      final painter = TextPainter(text: TextSpan(text: label, style: style), textDirection: Directionality.of(context))..layout();
      if (painter.width > longest) longest = painter.width;
      painter.dispose();
    }
    final room = MediaQuery.sizeOf(context).width / labels.length - 4;
    return MediaQuery.withClampedTextScaling(maxScaleFactor: (room / longest).clamp(0.8, 3.0).toDouble(), minScaleFactor: 0, child: child);
  }
}

Widget _withAd(Widget? ad, Widget nav) => ad == null ? nav : Column(mainAxisSize: MainAxisSize.min, children: [ad, nav]);

Widget _badged(IconData icon, bool alert) => alert ? Badge(child: Icon(icon)) : Icon(icon);

class _ParentsCanSeeBanner extends StatelessWidget {
  const _ParentsCanSeeBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            Icon(Icons.visibility_outlined, size: 16, color: scheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr(context, '부모님이 이 가계부를 볼 수 있어요'),
                  style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 13)),
            ),
          ]),
        ),
      ),
    );
  }
}
