import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

/// Page frame: title, one line of help, actions, then content.
class OfficePage extends StatelessWidget {
  const OfficePage({super.key, required this.title, this.help, this.actions = const [], required this.children, this.maxWidth = 1320});
  final String title;
  final String? help;
  final List<Widget> actions, children;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final gutter = box.maxWidth < 700 ? 16.0 : 28.0;
        final side = gutter + ((box.maxWidth - gutter * 2 - maxWidth) / 2).clamp(0.0, double.infinity);
        return ListView(padding: EdgeInsets.fromLTRB(side, 24, side, 48), children: [
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 20, runSpacing: 14, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(title, style: context.text.headlineMedium)),
                if (help != null) Text(help!, style: context.text.bodyMedium!.copyWith(color: context.colors.muted)),
              ]),
            ),
            if (actions.isNotEmpty) Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
          ]),
          const SizedBox(height: 22),
          ...children,
        ]);
      });
}

/// Two panes side by side, stacked when there is no room.
class TwoPanes extends StatelessWidget {
  const TwoPanes({super.key, required this.first, required this.second, this.ratio = (1, 1), this.breakAt = 940});
  final Widget first, second;
  final (int, int) ratio;
  final double breakAt;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => box.maxWidth < breakAt
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, const SizedBox(height: 24), second])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: ratio.$1, child: first),
              const SizedBox(width: 24),
              Expanded(flex: ratio.$2, child: second),
            ]));
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.help, this.trailing});
  final String text;
  final String? help;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final title = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(text, style: context.text.titleLarge)),
      if (help != null) Text(help!, style: context.text.bodySmall),
    ]);
    final below = trailing != null && trailing is! IconButton && MediaQuery.sizeOf(context).width < 620;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: below
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [title, const SizedBox(height: 10), trailing!])
          : Row(children: [Expanded(child: title), if (trailing != null) trailing!]),
    );
  }
}

/// Rows separated by lines inside one card.
class RowsCard extends StatelessWidget {
  const RowsCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => MediCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(), w],
        ]),
      );
}

class HoverBar extends StatelessWidget {
  const HoverBar({super.key, required this.fraction, required this.tip, this.color, this.height = 12});
  final double fraction, height;
  final String tip;
  final Color? color;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Container(
          height: height + 10,
          color: Colors.transparent,
          alignment: Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: context.still ? fraction : 0, end: fraction.clamp(0.0, 1.0)),
            duration: Duration(milliseconds: context.still ? 0 : 500),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => FractionallySizedBox(
                widthFactor: v == 0 ? 0.004 : v,
                child: Container(
                    height: height,
                    decoration: BoxDecoration(color: color ?? context.colors.primary, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))))),
          ),
        ),
      );
}

class LegendKey extends StatelessWidget {
  const LegendKey(this.color, this.label, {super.key});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 7),
        Text(label, style: context.text.bodySmall),
      ]);
}

class DayPicker extends StatelessWidget {
  const DayPicker({super.key, required this.day, required this.onChanged, this.first});
  final DateTime day;
  final DateTime? first;
  final ValueChanged<DateTime> onChanged;

  // Calendar arithmetic, so a clock change never skips or repeats a day.
  DateTime _shift(int by) => DateTime(day.year, day.month, day.day + by);

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final canGoBack = first == null || _shift(-1).compareTo(first!) >= 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Previous day', onPressed: canGoBack ? () => onChanged(_shift(-1)) : null, icon: const Icon(Icons.chevron_left_rounded)),
      Flexible(
        child: OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                  context: context,
                  initialDate: day,
                  firstDate: first ?? today.subtract(const Duration(days: 365)),
                  lastDate: today.add(const Duration(days: 365)));
              if (picked != null) onChanged(dateOnly(picked));
            },
            icon: const Icon(Icons.calendar_month_rounded, size: 19),
            label: Text(day == today ? 'Today, ${day.day} ${monthShort(day)}' : shortDate(day))),
      ),
      IconButton(tooltip: 'Next day', onPressed: () => onChanged(_shift(1)), icon: const Icon(Icons.chevron_right_rounded)),
      if (day != today) TextButton(onPressed: () => onChanged(today), child: const Text('Today')),
    ]);
  }
}

Future<T?> showPanel<T>(BuildContext context, Widget child, {double width = 520}) => showDialog<T>(
    context: context,
    builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width, maxHeight: MediaQuery.sizeOf(context).height * .9),
            child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: child))));

class PanelTitle extends StatelessWidget {
  const PanelTitle(this.title, {super.key, this.text});
  final String title;
  final String? text;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(title, style: context.text.headlineSmall)),
          if (text != null) Text(text!, style: context.text.bodySmall),
        ])),
        IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
      ]);
}
