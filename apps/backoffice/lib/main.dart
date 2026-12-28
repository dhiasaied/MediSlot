import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:medislot_core/medislot_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  final preferences = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [
    preferencesProvider.overrideWithValue(preferences),
    tokenStoreProvider.overrideWithValue(const SecureTokenStore('medislot.office.session')),
  ], child: const OfficeApp()));
}
