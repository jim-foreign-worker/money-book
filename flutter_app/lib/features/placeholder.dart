import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// 아직 만들지 않은 화면.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(AppLocalizations.of(context).comingSoon),
        ]),
      ),
    );
  }
}
