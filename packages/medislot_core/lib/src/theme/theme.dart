import 'package:flutter/material.dart';

import 'palette.dart';

const _font = 'packages/medislot_core/Atkinson';

ThemeData medislotTheme(MediPalette p) {
  final scheme = ColorScheme(
    brightness: p.dark ? Brightness.dark : Brightness.light,
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.tint,
    onPrimaryContainer: p.ink,
    secondary: p.open,
    onSecondary: p.onOpen,
    secondaryContainer: p.tint,
    onSecondaryContainer: p.ink,
    error: p.danger.ink,
    onError: p.dark ? p.canvas : Colors.white,
    surface: p.surface,
    onSurface: p.ink,
    onSurfaceVariant: p.muted,
    outline: p.muted,
    outlineVariant: p.line,
    surfaceContainerHighest: p.sunken,
    inverseSurface: p.lip,
    onInverseSurface: p.dark ? p.ink : p.canvas,
    surfaceTint: Colors.transparent,
  );
  TextStyle style(double size, FontWeight weight, double height, {double spacing = 0, Color? color}) => TextStyle(
      fontFamily: _font, fontSize: size, fontWeight: weight, height: height, letterSpacing: spacing, color: color ?? p.ink);
  final text = TextTheme(
    displaySmall: style(34, FontWeight.w700, 1.12, spacing: -0.7),
    headlineMedium: style(27, FontWeight.w700, 1.18, spacing: -0.4),
    headlineSmall: style(22, FontWeight.w700, 1.25, spacing: -0.2),
    titleLarge: style(19, FontWeight.w700, 1.3),
    titleMedium: style(16.5, FontWeight.w600, 1.35),
    titleSmall: style(15, FontWeight.w600, 1.35),
    bodyLarge: style(16.5, FontWeight.w400, 1.5),
    bodyMedium: style(15, FontWeight.w400, 1.45),
    bodySmall: style(13.5, FontWeight.w400, 1.4, color: p.muted),
    labelLarge: style(15.5, FontWeight.w600, 1.2),
    labelMedium: style(13.5, FontWeight.w600, 1.2),
    labelSmall: style(12.5, FontWeight.w600, 1.2, color: p.muted),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color, width: width));
  const size = Size(48, 50);
  const padding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: _font,
    textTheme: text,
    extensions: [p],
    scaffoldBackgroundColor: p.canvas,
    canvasColor: p.canvas,
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    splashFactory: InkSparkle.splashFactory,
    hoverColor: p.primary.withValues(alpha: .06),
    appBarTheme: AppBarTheme(
        backgroundColor: p.canvas, foregroundColor: p.ink, elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: text.titleLarge),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: size, padding: padding, shape: shape, textStyle: text.labelLarge)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: size, padding: padding, shape: shape, textStyle: text.labelLarge, foregroundColor: p.ink,
            side: BorderSide(color: p.line, width: 1.4))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            minimumSize: const Size(48, 48), shape: shape, textStyle: text.labelLarge, foregroundColor: p.primary)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: p.ink)),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(44, 46)),
            side: WidgetStatePropertyAll(BorderSide(color: p.line)),
            shape: WidgetStatePropertyAll(shape),
            textStyle: WidgetStatePropertyAll(text.labelMedium),
            backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.tint : p.surface),
            foregroundColor: WidgetStatePropertyAll(p.ink))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: p.surface, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        labelStyle: text.bodyMedium!.copyWith(color: p.muted), hintStyle: text.bodyMedium!.copyWith(color: p.muted),
        helperStyle: text.bodySmall, helperMaxLines: 3, errorMaxLines: 3,
        border: field(p.line), enabledBorder: field(p.dark ? p.muted.withValues(alpha: .6) : p.muted.withValues(alpha: .55)),
        focusedBorder: field(p.primary, 2), errorBorder: field(p.danger.ink), focusedErrorBorder: field(p.danger.ink, 2)),
    snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating, backgroundColor: p.dark ? p.ink : p.lip,
        contentTextStyle: text.bodyMedium!.copyWith(color: p.canvas), shape: shape, elevation: 0),
    dialogTheme: DialogThemeData(
        backgroundColor: p.surface, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: text.headlineSmall, contentTextStyle: text.bodyMedium),
    bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface, showDragHandle: true, dragHandleColor: p.line, elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface, indicatorColor: p.tint, elevation: 0, height: 72,
        iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.primary : p.muted, size: 25)),
        labelTextStyle: WidgetStateProperty.resolveWith(
            (s) => text.labelSmall!.copyWith(color: s.contains(WidgetState.selected) ? p.ink : p.muted))),
    switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onPrimary : p.muted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.primary : p.sunken),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.primary : p.muted)),
    sliderTheme: SliderThemeData(
        activeTrackColor: p.primary, thumbColor: p.primary, inactiveTrackColor: p.line, trackHeight: 6,
        inactiveTickMarkColor: Colors.transparent, activeTickMarkColor: Colors.transparent,
        valueIndicatorColor: p.lip, valueIndicatorTextStyle: text.labelLarge!.copyWith(color: p.dark ? p.ink : p.canvas)),
    popupMenuTheme: PopupMenuThemeData(
        color: p.surface, elevation: 3, textStyle: text.bodyMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.line))),
    tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: p.dark ? p.ink : p.lip, borderRadius: BorderRadius.circular(10)),
        textStyle: text.labelMedium!.copyWith(color: p.canvas), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: _RiseTransition(), TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: _RiseTransition(), TargetPlatform.macOS: _RiseTransition(), TargetPlatform.linux: _RiseTransition(),
    }),
  );
}

/// Pages rise a little out of the edge, like a card leaving its slot.
class _RiseTransition extends PageTransitionsBuilder {
  const _RiseTransition();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondary, Widget child) {
    if (context.still) return child;
    final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
        opacity: curve,
        child: SlideTransition(position: Tween(begin: const Offset(0, .035), end: Offset.zero).animate(curve), child: child));
  }
}
