import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/money_book_app.dart';
import 'data/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = await openRepository();
  runApp(ProviderScope(
    overrides: [repositoryProvider.overrideWithValue(repository)],
    child: const MoneyBookApp(),
  ));
}
