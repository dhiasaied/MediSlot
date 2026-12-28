import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';

class ModelScreen extends ConsumerWidget {
  const ModelScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => OfficePage(
        title: 'Prediction model',
        help: 'How the no-show estimate was built and how far it can be trusted.',
        children: [
          AsyncView(value: ref.watch(modelProvider), onRetry: () => ref.invalidate(modelProvider), builder: (m) => _Model(m)),
        ],
      );
}

const _algorithms = {'baseline_rate': 'Average rate only', 'logistic_regression': 'Logistic regression', 'gradient_boosting': 'Gradient boosting'};

class _Model extends StatelessWidget {
  const _Model(this.m);
  final Json m;
  @override
  Widget build(BuildContext context) {
    final test = m['test'] as Json, live = List<Json>.from(m['live']), importance = List<Json>.from(m['importance']);
    final top = (importance.first['value'] as num).toDouble();
    String f(num v, [int d = 3]) => v.toStringAsFixed(d);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Callout(
          tone: context.colors.attention,
          icon: Icons.science_rounded,
          title: 'Trained on synthetic data',
          text: 'These results describe a generated population, not real patients. Retrain and validate on approved local data before any clinical use.'),
      const SizedBox(height: 24),
      TwoPanes(
        first: MediCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Heading(_algorithms[m['algorithm']] ?? m['algorithm'],
                help: 'Version ${m['version']}, ${m['rows']['train']} visits for training, ${m['rows']['test']} later visits for the test'),
            for (final (label, value, note) in [
              ('ROC AUC', f(test['roc_auc']), 'Ranking quality: 0.5 is chance, 1 is perfect'),
              ('Average precision', f(test['pr_auc']), 'Compare with the base rate, ${percent(m['base_rate'])}'),
              ('Brier score', f(test['brier']), 'Error of the probabilities, lower is better'),
              ('High band, precision', percent(test['high_band_precision']), 'Of the visits flagged high, this share was missed'),
              ('High band, recall', percent(test['high_band_recall']), 'Of the missed visits, this share was flagged high'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: context.text.titleSmall),
                    Text(note, style: context.text.bodySmall),
                  ])),
                  Text(value, style: context.text.titleLarge),
                ]),
              ),
          ]),
        ),
        second: MediCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Heading('Do the percentages hold?', help: 'Each point is one eighth of the test visits. On the line, the estimate is exactly right.'),
            CalibrationChart(points: [for (final p in m['calibration']) Offset((p['predicted'] as num).toDouble(), (p['observed'] as num).toDouble())]),
          ]),
        ),
      ),
      const SizedBox(height: 24),
      TwoPanes(
        first: MediCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Heading('What matters most', help: 'Loss of accuracy when one input is shuffled'),
            for (final i in importance.take(8))
              Row(children: [
                SizedBox(width: 178, child: Text(i['label'], style: context.text.bodyMedium)),
                const SizedBox(width: 10),
                Expanded(child: HoverBar(fraction: (i['value'] as num) / top, tip: '${i['label']}: ${f(i['value'], 4)}')),
              ]),
          ]),
        ),
        second: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MediCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Heading('In this clinic', help: 'Estimates compared with what happened'),
              if (live.isEmpty) Text('No finished visit has an estimate yet.', style: context.text.bodyMedium),
              for (final b in live)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    SizedBox(width: 76, child: Text({'low': 'Low', 'medium': 'Medium', 'high': 'High'}[b['band']]!, style: context.text.titleSmall)),
                    Expanded(child: Text('${percent(b['predicted'])} estimated, ${percent(b['observed'])} missed', style: context.text.bodyMedium)),
                    Text(plural(b['visits'], 'visit'), style: context.text.bodySmall),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          MediCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Heading('Models compared', help: 'Log loss on the validation visits, lower is better. Runs are kept in MLflow.'),
              for (final x in List<Json>.from(m['candidates']))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Expanded(child: Text(_algorithms[x['name']] ?? x['name'], style: context.text.titleSmall)),
                    if (x['selected'] == true) ...[Pill('In use', tone: context.colors.good, icon: Icons.check_rounded), const SizedBox(width: 10)],
                    Text(f(x['log_loss'], 4), style: context.text.titleSmall),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class CalibrationChart extends StatefulWidget {
  const CalibrationChart({super.key, required this.points});
  final List<Offset> points;
  @override
  State<CalibrationChart> createState() => _CalibrationChartState();
}

class _CalibrationChartState extends State<CalibrationChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final top = widget.points.fold(.1, (m, p) => [m, p.dx, p.dy].reduce((a, b) => a > b ? a : b));
    final limit = (top * 10).ceil() / 10;
    return Semantics(
      label: 'Estimated against observed share of missed visits: '
          '${widget.points.map((p) => '${percent(p.dx)} estimated, ${percent(p.dy)} observed').join('; ')}',
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, box) {
          final size = Size(box.maxWidth, 280);
          Offset at(Offset p) => Offset(40 + p.dx / limit * (size.width - 56), size.height - 28 - p.dy / limit * (size.height - 40));
          return MouseRegion(
            onExit: (_) => setState(() => _hover = null),
            onHover: (e) {
              var best = 0;
              for (var i = 1; i < widget.points.length; i++) {
                if ((at(widget.points[i]) - e.localPosition).distance < (at(widget.points[best]) - e.localPosition).distance) best = i;
              }
              if (_hover != best) setState(() => _hover = best);
            },
            child: CustomPaint(size: size, painter: _CalibrationPainter(widget.points, limit, at, _hover, context.colors, context.text.labelSmall!)),
          );
        }),
        const SizedBox(height: 6),
        Text(
            _hover == null
                ? 'Across: estimated. Up: observed.'
                : '${percent(widget.points[_hover!].dx)} estimated, ${percent(widget.points[_hover!].dy)} observed',
            style: context.text.bodySmall),
      ]),
    );
  }
}

class _CalibrationPainter extends CustomPainter {
  _CalibrationPainter(this.points, this.limit, this.at, this.hover, this.c, this.label);
  final List<Offset> points;
  final double limit;
  final Offset Function(Offset) at;
  final int? hover;
  final MediPalette c;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = c.line..strokeWidth = 1;
    for (var v = 0.0; v <= limit + .001; v += limit > .5 ? .2 : .1) {
      final p = at(Offset(v, v));
      canvas.drawLine(Offset(40, p.dy), Offset(size.width - 16, p.dy), grid);
      _write(canvas, percent(v), Offset(0, p.dy - 8));
      _write(canvas, percent(v), Offset(p.dx - 8, size.height - 20));
    }
    canvas.drawLine(at(Offset.zero), at(Offset(limit, limit)), Paint()..color = c.muted..strokeWidth = 1.5);
    final path = Path()..addPolygon([for (final p in points) at(p)], false);
    canvas.drawPath(path, Paint()..color = c.primary..strokeWidth = 2..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round);
    for (final (i, p) in points.indexed) {
      canvas.drawCircle(at(p), i == hover ? 9 : 7, Paint()..color = c.surface);
      canvas.drawCircle(at(p), i == hover ? 7 : 5, Paint()..color = c.primary);
    }
  }

  void _write(Canvas canvas, String text, Offset at) =>
      (TextPainter(text: TextSpan(text: text, style: label), textDirection: TextDirection.ltr)..layout()).paint(canvas, at);

  @override
  bool shouldRepaint(_CalibrationPainter old) => old.hover != hover || old.points != points || old.c != c;
}

class AuditScreen extends ConsumerWidget {
  const AuditScreen({super.key});

  static String _label(String action) => switch (action) {
        'auth.login' => 'Signed in',
        'auth.refused' => 'Refused sign-in',
        'intake.read' => 'Read a questionnaire',
        'triage.review' => 'Reviewed an urgency level',
        'overbooking.open' => 'Opened second places',
        'overbooking.simulate' => 'Ran an overbooking simulation',
        'agent.fill' => 'Sent a slot to the waiting list',
        _ => () {
            final [entity, verb] = action.split('.');
            return '${entity[0].toUpperCase()}${entity.substring(1)}: ${verb.replaceAll('_', ' ')}';
          }(),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) => OfficePage(
        title: 'Audit log',
        help: 'Who did what, and when. Clinical content is never written here.',
        maxWidth: 980,
        actions: [IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(auditProvider), icon: const Icon(Icons.refresh_rounded))],
        children: [
          AsyncView(
            value: ref.watch(auditProvider),
            onRetry: () => ref.invalidate(auditProvider),
            builder: (rows) => rows.isEmpty
                ? const StateNotice(title: 'Nothing recorded yet', text: 'Actions appear here as people use MediSlot.')
                : RowsCard(children: [
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Row(children: [
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${_label(r['action'])}${r['entity_id'] == null || r['entity'] == 'user' ? '' : ', ${r['entity']} ${r['entity_id']}'}',
                                style: context.text.titleSmall),
                            Text([r['who'], if (r['detail'] != null) ...(r['detail'] as Map).entries.map((e) => '${e.key} ${e.value}')].join(', '),
                                style: context.text.bodySmall),
                          ])),
                          const SizedBox(width: 10),
                          Text('${relativeDay(clinicTime(r['created_at']))}, ${clock(clinicTime(r['created_at']))}', style: context.text.bodySmall),
                        ]),
                      ),
                  ]),
          ),
        ],
      );
}
