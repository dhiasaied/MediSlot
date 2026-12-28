import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';

/// Conversation before the visit. The server chooses every question; this screen only shows them.
class IntakeScreen extends ConsumerStatefulWidget {
  const IntakeScreen({super.key, required this.visitId});
  final int visitId;
  @override
  ConsumerState<IntakeScreen> createState() => _IntakeScreenState();
}

class _IntakeScreenState extends ConsumerState<IntakeScreen> {
  final _scroll = ScrollController();
  Intake? _latest;
  bool _sending = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _answer(Question question, Object value) async {
    setState(() => _sending = true);
    try {
      final next = Intake.fromJson(
          await ref.read(apiProvider).post('/appointments/${widget.visitId}/intake/answer', {'key': question.key, 'value': value}));
      if (!mounted) return;
      setState(() => _latest = next);
      if (next.question == null) refreshVisits(ref, widget.visitId);
      _toEnd();
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final end = _scroll.position.maxScrollExtent;
        context.still ? _scroll.jumpTo(end) : _scroll.animateTo(end, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      });

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(intakeProvider(widget.visitId));
    ref.listen(intakeProvider(widget.visitId), (_, next) => next.hasValue ? _toEnd() : null);
    final intake = _latest ?? loaded.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Prepare your visit')),
      body: intake == null
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: AsyncView<Intake>(
                  value: loaded, onRetry: () => ref.invalidate(intakeProvider(widget.visitId)), builder: (_) => const SizedBox()))
          : Column(children: [
              Expanded(
                child: PageBody(controller: _scroll, maxWidth: 620, padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
                  for (final (i, m) in intake.messages.indexed) _Bubble(key: ValueKey(i), line: m, urgent: _urgent(intake, m)),
                ]),
              ),
              _panel(context, intake),
            ]),
    );
  }

  bool _urgent(Intake intake, ChatLine m) => !m.fromPatient && intake.state.status == 'escalated' && m.text.contains('emergency department');

  Widget _panel(BuildContext context, Intake intake) {
    final question = intake.question;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.line))),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * .52),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: question == null
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FilledButton(
                          onPressed: () => context.canPop() ? context.pop() : context.go('/home'), child: const Text('Back to my visit')),
                    ])
                  : IgnorePointer(
                      ignoring: _sending,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 150),
                        opacity: _sending ? .45 : 1,
                        child: AnswerInput(key: ValueKey(question.key), question: question, onAnswer: (v) => _answer(question, v)),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.line, required this.urgent});
  final ChatLine line;
  final bool urgent;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, mine = line.fromPatient;
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        margin: EdgeInsets.only(top: 10, left: mine ? 48 : 0, right: mine ? 0 : 36),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
            color: urgent ? c.danger.soft : mine ? c.primary : c.surface,
            border: mine ? null : Border.all(color: urgent ? c.danger.ink : c.line, width: urgent ? 2 : 1),
            borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(mine ? 18 : 5),
                bottomRight: Radius.circular(mine ? 5 : 18))),
        child: Semantics(
          label: mine ? 'You' : 'MediSlot',
          liveRegion: urgent,
          child: Text(line.text, style: context.text.bodyLarge!.copyWith(color: mine ? c.onPrimary : c.ink, fontWeight: urgent ? FontWeight.w600 : null)),
        ),
      ),
    );
    if (context.still) return bubble;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child)),
      child: bubble,
    );
  }
}

/// One input per kind of question.
class AnswerInput extends StatefulWidget {
  const AnswerInput({super.key, required this.question, required this.onAnswer});
  final Question question;
  final ValueChanged<Object> onAnswer;
  @override
  State<AnswerInput> createState() => _AnswerInputState();
}

class _AnswerInputState extends State<AnswerInput> {
  final _text = TextEditingController();
  final Set<String> _picked = {};
  double _level = 0;

  static const _none = 'None of these';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _toggle(String option) => setState(() {
        if (_picked.remove(option)) return;
        if (option == _none) {
          _picked.clear();
        } else {
          _picked.remove(_none);
        }
        _picked.add(option);
      });

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    switch (q.kind) {
      case 'choice':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, o) in q.options.indexed)
            Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: OutlinedButton(onPressed: () => widget.onAnswer(o), child: Text(o, textAlign: TextAlign.center))),
        ]);
      case 'multi':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final o in q.options)
            CheckboxListTile(
                value: _picked.contains(o),
                onChanged: (_) => _toggle(o),
                title: Text(o, style: context.text.bodyLarge),
                contentPadding: EdgeInsets.zero,
                visualDensity: const VisualDensity(vertical: -2),
                controlAffinity: ListTileControlAffinity.leading),
          const SizedBox(height: 10),
          FilledButton(onPressed: _picked.isEmpty ? null : () => widget.onAnswer(_picked.toList()), child: const Text('Continue')),
        ]);
      case 'scale':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${_level.round()}', style: context.text.displaySmall, textAlign: TextAlign.center),
          Slider(
              value: _level,
              max: 10,
              divisions: 10,
              semanticFormatterCallback: (v) => '${v.round()} out of 10',
              onChanged: (v) => setState(() => _level = v)),
          Text(q.hint, style: context.text.bodySmall, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => widget.onAnswer(_level.round()), child: const Text('Continue')),
        ]);
      default:
        final empty = _text.text.trim().isEmpty;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
              controller: _text,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: q.hint.isEmpty ? 'Your answer' : q.hint)),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: empty && !q.optional ? null : () => widget.onAnswer(_text.text.trim()),
              child: Text(empty && q.optional ? 'Nothing to add' : 'Send')),
        ]);
    }
  }
}
