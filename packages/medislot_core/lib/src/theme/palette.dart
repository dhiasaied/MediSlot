import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Converts an OKLCH colour to sRGB. Equal lightness looks equally light for every hue, so contrast stays
/// the same whichever colour a person picks. Colours outside the screen's range lose chroma, not lightness.
Color oklch(double l, double c, double h) {
  final a = math.cos(h * math.pi / 180), b = math.sin(h * math.pi / 180);
  for (var chroma = c; ; chroma -= 0.004) {
    final k = math.max(chroma, 0.0);
    final rgb = _linear(l, a * k, b * k);
    if (k == 0 || rgb.every((v) => v >= -0.0005 && v <= 1.0005)) {
      final v = [for (final x in rgb) _gamma(x.clamp(0.0, 1.0))];
      return Color.from(alpha: 1, red: v[0], green: v[1], blue: v[2]);
    }
  }
}

List<double> _linear(double l, double a, double b) {
  final x = math.pow(l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final y = math.pow(l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final z = math.pow(l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return [
    4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
    -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
    -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z,
  ];
}

double _gamma(double v) => v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4) - 0.055;

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// A colour used in pairs: text or icon on its own soft background.
@immutable
class Tone {
  const Tone(this.ink, this.soft);
  final Color ink, soft;
}

/// Every colour of the interface, derived from one hue and one strength.
///
/// [good], [attention] and [danger] never follow the picked hue: a warning has to look the same for everyone.
@immutable
class MediPalette extends ThemeExtension<MediPalette> {
  const MediPalette._({
    required this.dark,
    required this.canvas,
    required this.surface,
    required this.sunken,
    required this.line,
    required this.ink,
    required this.muted,
    required this.primary,
    required this.onPrimary,
    required this.tint,
    required this.lip,
    required this.open,
    required this.onOpen,
    required this.openSoft,
    required this.good,
    required this.attention,
    required this.danger,
  });

  factory MediPalette.from({required double hue, double strength = 0.5, bool dark = false}) {
    final k = 0.35 + strength.clamp(0.0, 1.0) * 1.3;
    // The open-slot colour sits across the wheel, so "free" always stands out from "booked".
    final open = (hue + 190) % 360;
    if (dark) {
      return MediPalette._(
        dark: true,
        canvas: oklch(0.185, 0.014 * k, hue),
        surface: oklch(0.235, 0.018 * k, hue),
        sunken: oklch(0.205, 0.016 * k, hue),
        line: oklch(0.34, 0.022 * k, hue),
        ink: oklch(0.95, 0.008 * k, hue),
        muted: oklch(0.76, 0.02 * k, hue),
        primary: oklch(0.80, 0.085 * k, hue),
        onPrimary: oklch(0.21, 0.04 * k, hue),
        tint: oklch(0.31, 0.04 * k, hue),
        lip: oklch(0.12, 0.012 * k, hue),
        open: oklch(0.80, 0.10 * k, open),
        onOpen: oklch(0.24, 0.05 * k, open),
        openSoft: oklch(0.32, 0.04 * k, open),
        good: Tone(oklch(0.83, 0.12, 155), oklch(0.31, 0.045, 155)),
        attention: Tone(oklch(0.85, 0.12, 80), oklch(0.33, 0.05, 80)),
        danger: Tone(oklch(0.80, 0.12, 25), oklch(0.33, 0.07, 25)),
      );
    }
    return MediPalette._(
      dark: false,
      canvas: oklch(0.972, 0.007 * k, hue),
      surface: oklch(0.998, 0.001, hue),
      sunken: oklch(0.945, 0.012 * k, hue),
      line: oklch(0.885, 0.016 * k, hue),
      ink: oklch(0.26, 0.035 * k, hue),
      muted: oklch(0.475, 0.03 * k, hue),
      primary: oklch(0.445, 0.085 * k, hue),
      onPrimary: oklch(0.99, 0.004, hue),
      tint: oklch(0.925, 0.03 * k, hue),
      lip: oklch(0.29, 0.045 * k, hue),
      open: oklch(0.82, 0.105 * k, open),
      onOpen: oklch(0.29, 0.06 * k, open),
      openSoft: oklch(0.945, 0.035 * k, open),
      good: Tone(oklch(0.43, 0.09, 155), oklch(0.94, 0.04, 155)),
      attention: Tone(oklch(0.45, 0.09, 70), oklch(0.94, 0.055, 80)),
      danger: Tone(oklch(0.46, 0.15, 25), oklch(0.94, 0.03, 25)),
    );
  }

  final bool dark;
  final Color canvas, surface, sunken, line, ink, muted, primary, onPrimary, tint, lip, open, onOpen, openSoft;
  final Tone good, attention, danger;

  Tone get brand => Tone(primary, tint);
  Tone get neutral => Tone(muted, sunken);
  Tone get free => Tone(dark ? open : onOpen, openSoft);

  @override
  MediPalette copyWith() => this;

  @override
  MediPalette lerp(MediPalette? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    Tone tone(Tone a, Tone b) => Tone(c(a.ink, b.ink), c(a.soft, b.soft));
    return MediPalette._(
      dark: t < 0.5 ? dark : other.dark,
      canvas: c(canvas, other.canvas),
      surface: c(surface, other.surface),
      sunken: c(sunken, other.sunken),
      line: c(line, other.line),
      ink: c(ink, other.ink),
      muted: c(muted, other.muted),
      primary: c(primary, other.primary),
      onPrimary: c(onPrimary, other.onPrimary),
      tint: c(tint, other.tint),
      lip: c(lip, other.lip),
      open: c(open, other.open),
      onOpen: c(onOpen, other.onOpen),
      openSoft: c(openSoft, other.openSoft),
      good: tone(good, other.good),
      attention: tone(attention, other.attention),
      danger: tone(danger, other.danger),
    );
  }
}

extension PaletteOf on BuildContext {
  MediPalette get colors => Theme.of(this).extension<MediPalette>()!;
  TextTheme get text => Theme.of(this).textTheme;
  bool get still => MediaQuery.disableAnimationsOf(this);
}
