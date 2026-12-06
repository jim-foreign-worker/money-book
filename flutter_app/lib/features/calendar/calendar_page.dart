import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../placeholder.dart';

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlaceholderPage(title: AppLocalizations.of(context).tabCalendar, icon: Icons.calendar_month);
}
