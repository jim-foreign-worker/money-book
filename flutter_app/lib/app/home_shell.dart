import 'package:material_ui/material_ui.dart';

import '../features/accounts/accounts_page.dart';
import '../features/calendar/calendar_page.dart';
import '../features/settings/settings_page.dart';
import '../features/statistics/statistics_page.dart';
import '../features/transactions/transactions_page.dart';
import '../l10n/app_localizations.dart';

/// 하단 탭(휴대폰) / 왼쪽 레일(태블릿·Mac·Windows). 폭 기준으로 자동 전환.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = <Widget>[
    TransactionsPage(),
    CalendarPage(),
    AccountsPage(),
    StatisticsPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final destinations = [
      (Icons.list_alt_outlined, Icons.list_alt, l.tabTransactions),
      (Icons.calendar_month_outlined, Icons.calendar_month, l.tabCalendar),
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, l.tabAccounts),
      (Icons.pie_chart_outline, Icons.pie_chart, l.tabStatistics),
      (Icons.settings_outlined, Icons.settings, l.tabSettings),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final body = IndexedStack(index: _index, children: _pages);

    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final (icon, selected, label) in destinations)
                NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final (icon, selected, label) in destinations)
            NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
        ],
      ),
    );
  }
}
