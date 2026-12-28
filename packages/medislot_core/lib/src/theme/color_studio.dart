import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/slot.dart';
import 'palette.dart';
import 'theme_controller.dart';

const themePresets = <(String, double, double)>[
  ('Harbour', 232, .5), ('Lagoon', 195, .5), ('Sage', 155, .4), ('Olive', 115, .45), //
  ('Clay', 45, .5), ('Rosewood', 15, .45), ('Heather', 320, .4), ('Slate', 255, .15),
];

String hueName(double hue) => switch (hue % 360) {
      < 30 => 'Rose', < 60 => 'Terracotta', < 95 => 'Amber', < 130 => 'Olive', < 170 => 'Green', < 210 => 'Teal', //
      < 250 => 'Blue', < 285 => 'Indigo', < 325 => 'Violet', < 345 => 'Plum', _ => 'Rose',
    };

/// Interactive colour picker. Turning the ring repaints the whole app while the finger moves.
class ColorStudio extends ConsumerWidget {
  const ColorStudio({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeProvider);
    final control = ref.read(themeProvider.notifier);
    final controls = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Strength', style: context.text.titleSmall),
      Slider(
        value: choice.strength,
        divisions: 20,
        label: '${(choice.strength * 100).round()}%',
        semanticFormatterCallback: (v) => 'Colour strength ${(v * 100).round()} percent',
        onChanged: (v) => control.preview(choice.copyWith(strength: v)),
        onChangeEnd: (_) => control.save(),
      ),
      const SizedBox(height: 12),
      Text('Ready-made colours', style: context.text.titleSmall),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (name, hue, strength) in themePresets)
          _Preset(
              name: name,
              hue: hue,
              strength: strength,
              selected: choice.hue == hue && choice.strength == strength,
              onTap: () => control.apply(choice.copyWith(hue: hue, strength: strength))),
      ]),
      const SizedBox(height: 22),
      Text('Brightness', style: context.text.titleSmall),
      const SizedBox(height: 10),
      SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
          ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
          ButtonSegment(value: ThemeMode.system, label: Text('Auto'), icon: Icon(Icons.contrast_rounded)),
        ],
        selected: {choice.mode},
        onSelectionChanged: (s) => control.apply(choice.copyWith(mode: s.first)),
      ),
      const SizedBox(height: 18),
      Text('Warnings keep their own colours, so an urgent message looks the same for everyone.', style: context.text.bodySmall),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
            onPressed: choice == ThemeChoice(mode: choice.mode) ? null : () => control.apply(ThemeChoice(mode: choice.mode)),
            child: const Text('Reset colour')),
      ),
    ]);
    final ring = Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 290),
            child: HueRing(
                hue: choice.hue,
                strength: choice.strength,
                onChanged: (h) => control.preview(choice.copyWith(hue: h)),
                onChangeEnd: control.save)));
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 680
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: ring),
              const SizedBox(width: 40),
              Expanded(child: controls),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ring, const SizedBox(height: 28), controls]),
    );
  }
}

class _Preset extends StatelessWidget {
  const _Preset({required this.name, required this.hue, required this.strength, required this.selected, required this.onTap});
  final String name;
  final double hue, strength;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final own = MediPalette.from(hue: hue, strength: strength, dark: c.dark);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.tint : c.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? c.primary : c.line, width: selected ? 2 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 11, 14, 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _Chip(own.primary),
              const SizedBox(width: 3),
              _Chip(own.open),
              const SizedBox(width: 9),
              Text(name, style: context.text.labelMedium),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Container(width: 10, height: 20, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)));
}

class HueRing extends StatefulWidget {
  const HueRing({super.key, required this.hue, required this.strength, required this.onChanged, required this.onChangeEnd});
  final double hue, strength;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  State<HueRing> createState() => _HueRingState();
}

class _HueRingState extends State<HueRing> {
  final _focus = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _point(Offset at, double size) {
    final d = at - Offset(size / 2, size / 2);
    if (d.distance < 12) return;
    widget.onChanged(((d.direction * 180 / math.pi + 90) % 360).roundToDouble() % 360);
  }

  void _step(double by) {
    widget.onChanged((widget.hue + by) % 360);
    widget.onChangeEnd();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowUp => 5.0,
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowDown => -5.0,
      _ => 0.0,
    };
    if (by == 0) return KeyEventResult.ignored;
    _step(by);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      slider: true,
      label: 'App colour',
      value: hueName(widget.hue),
      increasedValue: hueName(widget.hue + 10),
      decreasedValue: hueName(widget.hue - 10),
      onIncrease: () => _step(10),
      onDecrease: () => _step(-10),
      child: Focus(
        focusNode: _focus,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: _key,
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(builder: (context, box) {
            final size = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                _focus.requestFocus();
                _point(d.localPosition, size);
              },
              onTapUp: (_) => widget.onChangeEnd(),
              // Both directions are claimed, so the page does not scroll while the ring turns.
              onVerticalDragUpdate: (d) => _point(d.localPosition, size),
              onVerticalDragEnd: (_) => widget.onChangeEnd(),
              onHorizontalDragUpdate: (d) => _point(d.localPosition, size),
              onHorizontalDragEnd: (_) => widget.onChangeEnd(),
              child: CustomPaint(
                painter: _RingPainter(widget.hue, widget.strength, c, _focused),
                child: ExcludeSemantics(
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const BrandMark(size: 58),
                      const SizedBox(height: 8),
                      Text(hueName(widget.hue), style: context.text.titleLarge),
                      Text('Turn the ring', style: context.text.bodySmall),
                    ]),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.hue, this.strength, this.c, this.focused);
  final double hue, strength;
  final MediPalette c;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), outer = size.width / 2 - 8;
    const count = 48, thickness = 34.0;
    // The ring is made of 48 small slots. The ones near the chosen hue rise out of it.
    for (var i = 0; i < count; i++) {
      final h = i * 360 / count;
      final gap = ((h - hue + 540) % 360 - 180).abs();
      final lift = math.max(0.0, 1 - gap / 22);
      final angle = (h - 90) * math.pi / 180;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);
      final rect = Rect.fromLTWH(outer - thickness - 4, -5.2, thickness - 6 + lift * 14, 10.4);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)),
          Paint()..color = MediPalette.from(hue: h, strength: math.max(strength, .25), dark: c.dark).primary);
      canvas.restore();
    }
    canvas.drawCircle(center, outer - thickness - 10, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = focused ? 3 : 1
      ..color = focused ? c.primary : c.line);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.hue != hue || old.strength != strength || old.focused != focused || old.c != c;
}
