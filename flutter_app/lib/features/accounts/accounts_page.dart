import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../placeholder.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlaceholderPage(title: AppLocalizations.of(context).tabAccounts, icon: Icons.account_balance_wallet);
}
