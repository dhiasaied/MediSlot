import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../theme/palette.dart';

/// MediSlot's mark: a card half way into its slot.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40, this.onDark = false});
  final double size;
  final bool onDark;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
        child: CustomPaint(size: Size(size, size), painter: _MarkPainter(onDark ? c.open : c.primary, onDark ? c.onPrimary : c.lip, c.open)));
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.card, this.lip, this.dot);
  final Color card, lip, dot;
  @override
  void paint(Canvas canvas, Size s) {
    // A card kept in its pocket: the thumb notch shows it is still there.
    final u = s.width / 40;
    canvas.drawRRect(RRect.fromLTRBR(8 * u, 4 * u, 32 * u, 32 * u, Radius.circular(4 * u)), Paint()..color = card);
    if (dot != card) {
      canvas.drawRRect(RRect.fromLTRBR(13 * u, 9.5 * u, 27 * u, 13 * u, Radius.circular(1.75 * u)), Paint()..color = dot);
    }
    final pocket = Path()..addRRect(RRect.fromLTRBR(3 * u, 18 * u, 37 * u, 36 * u, Radius.circular(5 * u)));
    final notch = Path()..addOval(Rect.fromCircle(center: Offset(20 * u, 18 * u), radius: 5.5 * u));
    canvas.drawPath(Path.combine(PathOperation.difference, pocket, notch), Paint()..color = lip);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.card != card || old.lip != lip || old.dot != dot;
}

class BrandName extends StatelessWidget {
  const BrandName({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'MediSlot',
        excludeSemantics: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          BrandMark(size: size),
          SizedBox(width: size * .28),
          Text('MediSlot', style: context.text.titleLarge!.copyWith(fontSize: size * .62, letterSpacing: -.4)),
        ]),
      );
}

/// A card that rises out of a slot and stays seated in it. Used for the thing that matters most on a page.
class SeatedCard extends StatelessWidget {
  const SeatedCard({super.key, required this.child, this.color, this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 22)});
  final Widget child;
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final card = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(color: color ?? c.primary, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: child,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ClipRect(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: context.still ? 0 : 1, end: 0),
            duration: const Duration(milliseconds: 620),
            curve: Curves.easeOutQuart,
            builder: (_, t, child) => FractionalTranslation(translation: Offset(0, t), child: child),
            child: card,
          ),
        ),
      ),
      SlotLip(color: c.lip),
    ]);
  }
}

class SlotLip extends StatelessWidget {
  const SlotLip({super.key, this.color, this.height = 13});
  final Color? color;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
      height: height, decoration: BoxDecoration(color: color ?? context.colors.lip, borderRadius: BorderRadius.circular(height / 2)));
}

/// Illustration for empty states: a slot with nothing in it yet.
class EmptySlot extends StatelessWidget {
  const EmptySlot({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        width: 110,
        child: Column(children: [
          Container(
              width: 74,
              height: 46,
              decoration: BoxDecoration(
                  color: c.openSoft,
                  border: Border.all(color: c.open, width: 2),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)))),
          const SlotLip(height: 11),
        ]),
      ),
    );
  }
}

/// Horizontal strip of days. A small bar under each day shows how much room is left.
class DayStrip extends StatelessWidget {
  const DayStrip({super.key, required this.days, required this.selected, required this.onSelect});
  final List<DaySlots> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return SizedBox(
      height: 88 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final day = days[i], on = dateOnly(day.date) == dateOnly(selected), free = day.free;
          return Semantics(
            button: true,
            selected: on,
            enabled: free > 0,
            label: '${longDate(day.date)}, ${free == 0 ? 'no free time' : plural(free, 'free time')}',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: free == 0 ? null : () => onSelect(day.date),
              child: AnimatedContainer(
                duration: Duration(milliseconds: context.still ? 0 : 200),
                width: 62 * scale,
                decoration: BoxDecoration(
                    color: on ? c.primary : free == 0 ? c.sunken : c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: on ? c.primary : c.line)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(weekdayShort(day.date), style: context.text.labelSmall!.copyWith(color: on ? c.onPrimary : c.muted)),
                  Text('${day.date.day}',
                      style: context.text.headlineSmall!.copyWith(color: on ? c.onPrimary : free == 0 ? c.muted : c.ink)),
                  const SizedBox(height: 5),
                  Container(
                      width: free == 0 ? 6 : 10 + 22 * (free / day.slots.length),
                      height: 5,
                      decoration: BoxDecoration(color: free == 0 ? c.line : c.open, borderRadius: BorderRadius.circular(3))),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Free times of one day. The chosen one lifts out of its slot.
class SlotPicker extends StatelessWidget {
  const SlotPicker({super.key, required this.slots, required this.selected, required this.onSelect});
  final List<Slot> slots;
  final Slot? selected;
  final ValueChanged<Slot> onSelect;

  @override
  Widget build(BuildContext context) {
    final free = slots.where((s) => s.available);
    final morning = free.where((s) => s.start.hour < 12).toList(), later = free.where((s) => s.start.hour >= 12).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (title, group) in [('Morning', morning), ('Afternoon', later)])
        if (group.isNotEmpty) ...[
          Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 10),
              child: Text(title, style: context.text.titleSmall!.copyWith(color: context.colors.muted))),
          Wrap(spacing: 10, runSpacing: 12, children: [
            for (final s in group) _TimeTab(slot: s, selected: s.raw == selected?.raw, onTap: () => onSelect(s)),
          ]),
        ],
    ]);
  }
}

class _TimeTab extends StatelessWidget {
  const _TimeTab({required this.slot, required this.selected, required this.onTap});
  final Slot slot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: clock(slot.start),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 78 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedPadding(
              duration: Duration(milliseconds: context.still ? 0 : 200),
              curve: Curves.easeOutBack,
              padding: EdgeInsets.fromLTRB(5, selected ? 0 : 7, 5, 0),
              child: AnimatedContainer(
                duration: Duration(milliseconds: context.still ? 0 : 160),
                width: double.infinity,
                alignment: Alignment.center,
                padding: EdgeInsets.fromLTRB(0, 10, 0, selected ? 16 : 9),
                decoration: BoxDecoration(
                    color: selected ? c.primary : c.openSoft, borderRadius: const BorderRadius.vertical(top: Radius.circular(11))),
                child: Text(clock(slot.start),
                    style: context.text.titleSmall!.copyWith(color: selected ? c.onPrimary : c.free.ink)),
              ),
            ),
            SlotLip(height: 6, color: selected ? c.lip : c.open),
          ]),
        ),
      ),
    );
  }
}
