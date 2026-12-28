import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [
    preferencesProvider.overrideWithValue(preferences),
    tokenStoreProvider.overrideWithValue(const SecureTokenStore('medislot.patient.session')),
  ], child: const PatientApp()));
}
