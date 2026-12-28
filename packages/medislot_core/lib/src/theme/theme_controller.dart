import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'palette.dart';
import 'theme.dart';

@immutable
class ThemeChoice {
  const ThemeChoice({this.hue = 232, this.strength = 0.5, this.mode = ThemeMode.system});
  final double hue, strength;
  final ThemeMode mode;

  ThemeChoice copyWith({double? hue, double? strength, ThemeMode? mode}) =>
      ThemeChoice(hue: hue ?? this.hue, strength: strength ?? this.strength, mode: mode ?? this.mode);

  MediPalette palette({required bool dark}) => MediPalette.from(hue: hue, strength: strength, dark: dark);
  ThemeData theme({required bool dark}) => medislotTheme(palette(dark: dark));

  @override
  bool operator ==(Object other) =>
      other is ThemeChoice && other.hue == hue && other.strength == strength && other.mode == mode;
  @override
  int get hashCode => Object.hash(hue, strength, mode);
}

/// Loaded in main(), before the first frame, so the app never flashes another colour.
final preferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main()'));

class ThemeController extends Notifier<ThemeChoice> {
  @override
  ThemeChoice build() {
    final prefs = ref.watch(preferencesProvider);
    const standard = ThemeChoice();
    return ThemeChoice(
      hue: prefs.getDouble('theme.hue') ?? standard.hue,
      strength: prefs.getDouble('theme.strength') ?? standard.strength,
      mode: ThemeMode.values.asNameMap()[prefs.getString('theme.mode')] ?? standard.mode,
    );
  }

  void preview(ThemeChoice choice) => state = choice;

  void save() {
    final prefs = ref.read(preferencesProvider);
    prefs.setDouble('theme.hue', state.hue);
    prefs.setDouble('theme.strength', state.strength);
    prefs.setString('theme.mode', state.mode.name);
  }

  void apply(ThemeChoice choice) {
    preview(choice);
    save();
  }
}

final themeProvider = NotifierProvider<ThemeController, ThemeChoice>(ThemeController.new);
