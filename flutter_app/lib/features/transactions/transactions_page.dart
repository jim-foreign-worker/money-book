import 'package:material_ui/material_ui.dart';

import '../../core/local_day.dart';
import '../../l10n/app_localizations.dart';

/// 일일 거래 목록. 2단계에서 로컬 DB(PowerSync) 연결.
class TransactionsPage extends StatelessWidget {
  const TransactionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final month = LocalDay.today().yearMonth;
    return Scaffold(
      appBar: AppBar(title: Text(MaterialLocalizations.of(context).formatMonthYear(month.firstDay.startDate))),
      body: Center(child: Text(l.emptyTransactions)),
      floatingActionButton: FloatingActionButton(
        tooltip: l.addTransaction,
        onPressed: () {},
        child: const Icon(Icons.add),
      ),
    );
  }
}
