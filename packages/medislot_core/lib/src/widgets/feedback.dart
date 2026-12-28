import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../theme/palette.dart';
import 'slot.dart';

String errorText(Object error) => error is ApiException ? error.message : 'Something went wrong. Try again in a moment.';

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Loading, error and data states of one request, faded between each other.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder, required this.onRetry, this.skeleton = 3});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback onRetry;
  final int skeleton;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Duration(milliseconds: context.still ? 0 : 220),
        layoutBuilder: (current, previous) => Stack(
            alignment: AlignmentDirectional.topStart,
            children: [for (final w in [...previous, if (current != null) current]) SizedBox(key: w.key, width: double.infinity, child: w)]),
        child: value.hasValue
            ? KeyedSubtree(key: const ValueKey('data'), child: builder(value.requireValue))
            : value.hasError
                ? StateNotice(
                    key: const ValueKey('error'),
                    icon: Icons.cloud_off_rounded,
                    title: 'This did not load',
                    text: errorText(value.error!),
                    action: 'Try again',
                    onAction: onRetry)
                : Skeleton(key: const ValueKey('wait'), rows: skeleton),
      );
}

/// Grows or shrinks with its child. A zero duration is not allowed there, so reduced motion skips it.
class SoftSize extends StatelessWidget {
  const SoftSize({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => context.still
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, alignment: Alignment.topCenter, child: child);
}

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.rows = 3});
  final int rows;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.still ? _pulse.stop() : _pulse.repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: .45).animate(_pulse),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < widget.rows; i++)
              Container(
                  height: 84,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: context.colors.sunken, borderRadius: BorderRadius.circular(18))),
          ]),
        ),
      );
}

/// Used for empty and error states: says what happened and what to do next.
class StateNotice extends StatelessWidget {
  const StateNotice({super.key, required this.title, required this.text, this.icon, this.action, this.onAction});
  final String title, text;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (icon == null) const EmptySlot() else Icon(icon, size: 40, color: context.colors.muted),
          const SizedBox(height: 16),
          Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Text(text, style: context.text.bodyMedium!.copyWith(color: context.colors.muted), textAlign: TextAlign.center)),
          if (action != null) ...[const SizedBox(height: 18), FilledButton(onPressed: onAction, child: Text(action!))],
        ]),
      );
}

/// A coloured message inside a page.
class Callout extends StatelessWidget {
  const Callout({super.key, required this.tone, required this.icon, required this.text, this.title, this.child});
  final Tone tone;
  final IconData icon;
  final String text;
  final String? title;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: tone.soft, borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: tone.ink, size: 22),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) Text(title!, style: context.text.titleSmall),
            Text(text, style: context.text.bodyMedium),
            if (child != null) ...[const SizedBox(height: 10), child!],
          ])),
        ]),
      );
}

/// Button that shows progress, blocks double taps and reports failures.
class ActionButton extends StatefulWidget {
  const ActionButton({super.key, required this.label, required this.onPressed, this.icon, this.outlined = false, this.danger = false});
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool outlined, danger;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final press = _busy || widget.onPressed == null ? null : _run;
    final child = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (_busy)
        const Padding(
            padding: EdgeInsets.only(right: 10), child: SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.4)))
      else if (widget.icon != null)
        Padding(padding: const EdgeInsets.only(right: 8), child: Icon(widget.icon, size: 20)),
      Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
    ]);
    if (widget.outlined) {
      return OutlinedButton(
          onPressed: press,
          style: widget.danger ? OutlinedButton.styleFrom(foregroundColor: c.danger.ink, side: BorderSide(color: c.danger.ink)) : null,
          child: child);
    }
    return FilledButton(
        onPressed: press,
        style: widget.danger ? FilledButton.styleFrom(backgroundColor: c.danger.ink, foregroundColor: c.dark ? c.canvas : Colors.white) : null,
        child: child);
  }
}

Future<bool> confirmDialog(BuildContext context,
        {required String title, required String text, required String action, String keep = 'Go back', bool danger = false}) async =>
    await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(title),
              content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(text)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: Text(keep)),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: danger
                        ? FilledButton.styleFrom(
                            backgroundColor: context.colors.danger.ink,
                            foregroundColor: context.colors.dark ? context.colors.canvas : Colors.white)
                        : null,
                    child: Text(action)),
              ],
            )) ??
    false;
