import 'package:flutter_test/flutter_test.dart';
import 'package:medislot_core/medislot_core.dart';

void main() {
  test('every hue, strength and mode keeps text readable', () {
    for (var hue = 0.0; hue < 360; hue += 7.5) {
      for (final strength in const [0.0, .5, 1.0]) {
        for (final dark in const [false, true]) {
          final c = MediPalette.from(hue: hue, strength: strength, dark: dark);
          final pairs = {
            'ink on canvas': (c.ink, c.canvas), 'ink on surface': (c.ink, c.surface), 'ink on tint': (c.ink, c.tint),
            'muted on surface': (c.muted, c.surface), 'muted on canvas': (c.muted, c.canvas), 'muted on sunken': (c.muted, c.sunken),
            'onPrimary': (c.onPrimary, c.primary), 'primary on surface': (c.primary, c.surface), 'onOpen': (c.onOpen, c.open),
            for (final (name, t) in [('good', c.good), ('attention', c.attention), ('danger', c.danger), ('brand', c.brand), ('free', c.free), ('neutral', c.neutral)])
              name: (t.ink, t.soft),
          };
          pairs.forEach((name, p) => expect(contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: '$name, hue $hue, strength $strength, dark $dark'));
        }
      }
    }
  });

  test('warning colours do not follow the chosen hue', () {
    expect(MediPalette.from(hue: 10).danger.ink, MediPalette.from(hue: 200).danger.ink);
  });

  // Prints the default colours for the icons and the loading page.
  test('default colours', () {
    final c = MediPalette.from(hue: 232);
    String hex(dynamic v) => '#${(v.value as int).toRadixString(16).substring(2)}';
    // ignore: avoid_print
    print('COLOURS canvas=${hex(c.canvas)} primary=${hex(c.primary)} open=${hex(c.open)} lip=${hex(c.lip)}');
  });
}
