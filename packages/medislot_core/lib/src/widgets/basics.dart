import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../theme/palette.dart';

class MediCard extends StatelessWidget {
  const MediCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(18), this.color, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color, border;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: color ?? c.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: border ?? c.line)),
      child: TapArea(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// An InkWell that screen readers announce as a button.
class TapArea extends StatelessWidget {
  const TapArea({super.key, required this.onTap, required this.child, this.borderRadius});
  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius? borderRadius;
  @override
  Widget build(BuildContext context) =>
      Semantics(button: onTap == null ? null : true, child: InkWell(onTap: onTap, borderRadius: borderRadius, child: child));
}

/// Short state label. It always carries words, so colour is never the only signal.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.tone, this.icon, this.leading});
  final String label;
  final Tone tone;
  final IconData? icon;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: tone.soft, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          if (icon != null) ...[Icon(icon, size: 15, color: tone.ink), const SizedBox(width: 5)],
          Flexible(child: Text(label, style: context.text.labelSmall!.copyWith(color: tone.ink), overflow: TextOverflow.ellipsis)),
        ]),
      );
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final VisitStatus status;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (tone, icon) = switch (status) {
      VisitStatus.booked => (c.brand, Icons.event_rounded),
      VisitStatus.confirmed => (c.good, Icons.check_circle_rounded),
      VisitStatus.arrived => (c.brand, Icons.how_to_reg_rounded),
      VisitStatus.completed => (c.neutral, Icons.done_all_rounded),
      VisitStatus.noShow => (c.attention, Icons.person_off_rounded),
      VisitStatus.cancelled => (c.neutral, Icons.event_busy_rounded),
    };
    return Pill(status.label, tone: tone, icon: icon);
  }
}

class UrgencyPill extends StatelessWidget {
  const UrgencyPill(this.urgency, {super.key});
  final Urgency urgency;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (tone, icon) = switch (urgency) {
      Urgency.routine => (c.neutral, Icons.remove_rounded),
      Urgency.soon => (c.brand, Icons.schedule_rounded),
      Urgency.urgent => (c.attention, Icons.priority_high_rounded),
      Urgency.emergency => (c.danger, Icons.emergency_rounded),
    };
    return Pill(urgency.label, tone: tone, icon: icon);
  }
}

/// No-show estimate for staff: one, two or three filled slots, plus the number.
class RiskPill extends StatelessWidget {
  const RiskPill({super.key, required this.risk, required this.band, this.compact = false});
  final double risk;
  final String band;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (tone, filled, word) = switch (band) {
      'high' => (c.attention, 3, 'High'),
      'medium' => (c.brand, 2, 'Medium'),
      _ => (c.neutral, 1, 'Low'),
    };
    return Semantics(
      label: '$word no-show estimate, ${percent(risk)}',
      excludeSemantics: true,
      child: Tooltip(
        message: '$word chance of a missed visit: ${percent(risk)}',
        child: Pill(compact ? percent(risk) : '$word ${percent(risk)}',
            tone: tone,
            leading: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 3; i++)
                Container(
                    width: 4,
                    height: 12,
                    margin: const EdgeInsets.only(right: 2),
                    decoration: BoxDecoration(
                        color: i < filled ? tone.ink : tone.ink.withValues(alpha: .22), borderRadius: BorderRadius.circular(2))),
            ])),
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 46});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(size * .3)),
        child: Text(initials(name),
            textScaler: TextScaler.noScaling,
            style: context.text.titleMedium!.copyWith(color: c.primary, fontSize: size * .36, height: 1)),
      ),
    );
  }
}

IconData specialtyIcon(String key) => switch (key) {
      'heart' => Icons.favorite_rounded,
      'skin' => Icons.face_retouching_natural_rounded,
      'child' => Icons.child_care_rounded,
      'motion' => Icons.accessibility_new_rounded,
      _ => Icons.medical_services_rounded,
    };

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 10),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: context.text.titleLarge))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class InfoLine extends StatelessWidget {
  const InfoLine({super.key, required this.icon, required this.text, this.strong = false});
  final IconData icon;
  final String text;
  final bool strong;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 20, color: context.colors.muted)),
          const SizedBox(width: 11),
          Expanded(child: Text(text, style: strong ? context.text.titleSmall : context.text.bodyMedium)),
        ]),
      );
}

/// Centres page content and keeps lines readable on wide screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 640, this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 32), this.onRefresh, this.controller});
  final List<Widget> children;
  final double maxWidth;
  final EdgeInsets padding;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side = ((box.maxWidth - maxWidth) / 2).clamp(0.0, double.infinity);
        final list = ListView(
            controller: controller,
            padding: padding.copyWith(left: padding.left + side, right: padding.right + side),
            children: children);
        return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
      });
}
