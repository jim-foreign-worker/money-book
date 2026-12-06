import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.tabSettings)),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.family_restroom),
          title: Text(l.settingsFamily),
          subtitle: Text(l.settingsFamilyHint),
          trailing: Text(l.comingSoon, style: Theme.of(context).textTheme.bodySmall),
        ),
        ListTile(leading: const Icon(Icons.language), title: Text(l.settingsLanguage)),
        AboutListTile(icon: const Icon(Icons.info_outline), applicationName: l.appTitle, child: Text(l.settingsAbout)),
      ]),
    );
  }
}
