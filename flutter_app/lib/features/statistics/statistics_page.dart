import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../placeholder.dart';

class StatisticsPage extends StatelessWidget {
  const StatisticsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlaceholderPage(title: AppLocalizations.of(context).tabStatistics, icon: Icons.pie_chart);
}
