import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medislot_backoffice/app.dart';
import 'package:medislot_core/medislot_core.dart';
import 'package:medislot_core/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const reviewed = {'id': 1, 'status': 'escalated', 'urgency': 'urgent', 'overridden': false, 'needs_human': true, 'reviewed': false};

Json staffVisit({int id = 5, int day = 0, int hour = 9, String status = 'booked'}) => visitJson(id: id, day: day, hour: hour, status: status, staff: true, intake: reviewed);

Json policy(double cost) => {'extra': 1, 'seen': 10.4, 'idle_minutes': 40.0, 'wait_per_patient': 4.2, 'overtime_minutes': 6.0, 'overtime_p90': 21.0, 'cost': cost};

FakeServer server(String role, {Map<String, Handler> more = const {}}) => FakeServer({
      ...more,
      'POST /auth/refresh': (_) => {'access_token': 'a', 'refresh_token': 'r', 'user': userJson(role)},
      'GET /me': (_) => userJson(role),
      'GET /clinic': (_) => clinicJson(),
      'GET /overview': (_) => {
            'today': {'visits': 14, 'arrived': 3, 'expected_misses': 2.4, 'high_risk': 3}, //
            'no_show_rate': .17, 'visits_28_days': 212, 'to_review': 2, 'refilled': 5, 'waiting': 4, 'to_call': 3,
            'weeks': [for (var i = 7; i >= 0; i--) {'week': moment(-7 * i, 0).substring(0, 10), 'completed': 40 + i, 'no_show': 8}],
          },
      'GET /board': (_) => {
            'lanes': [
              for (var lane = 0; lane < 3; lane++)
                {
                  'practitioner': practitionerJson,
                  'slots': [
                    for (final h in const [8, 9, 10, 11, 14, 15, 16])
                      for (final m in const [0, 30])
                        {
                          'starts_at': moment(0, h, m), 'ends_at': m == 0 ? moment(0, h, 30) : moment(0, h + 1), //
                          'state': h == 10 ? 'free' : h == 11 ? 'extra' : h == 14 ? 'held' : 'taken',
                          'appointments': h == 10 || h == 14 ? [] : [staffVisit(hour: h, status: h == 8 ? 'no_show' : h == 9 ? 'confirmed' : 'booked')],
                        },
                  ],
                },
            ],
          },
      'GET /triage': (_) => [{...staffVisit(day: 1), 'reason': 'My knee hurts since Sunday and it keeps me awake at night', 'confidence': .75}],
      'GET /appointments/{id}/intake': (_) => {
            ...reviewed, 'appointment_id': 5, 'question': null, 'estimate': 'urgent', 'confidence': .75, 'final_urgency': null, 'note': null, //
            'reviewer': null, 'reviewed_at': null, 'reasons': ['Discomfort rated 9 out of 10', 'Getting worse'], 'appointment': staffVisit(day: 1),
            'messages': [{'from': 'assistant', 'text': 'What would you like help with?'}, {'from': 'patient', 'text': 'My knee hurts'}],
            'summary': {
              'sections': [{'title': 'Reason for the visit', 'lines': [{'text': '“My knee hurts”', 'source': "Patient's answer"}]}],
              'missing': ['Medicines'], 'notice': 'It contains no diagnosis.',
            },
          },
      'GET /waitlist': (_) => [
            {'id': 3, 'specialty': specialtyJson, 'status': 'waiting', 'day_part': 'morning', 'practitioner': practitionerJson, 'auto_book': true, 'earliest': moment(0, 0).substring(0, 10), 'latest': moment(20, 0).substring(0, 10), 'created_at': moment(-2, 9), 'appointment_id': null, 'patient': patientJson, 'priority': 2}
          ],
      'GET /offers': (_) => [
            {'id': 2, 'entry_id': 3, 'starts_at': moment(1, 9), 'ends_at': moment(1, 9, 30), 'status': 'pending', 'expires_at': moment(0, 23), 'seconds_left': 1800, 'practitioner': practitionerJson, 'patient': patientJson}
          ],
      'GET /agents/runs': (_) => [
            {'id': 1, 'agent': 'waitlist', 'trigger': 'Visit #12 was cancelled', 'outcome': 'Offer sent', 'created_at': moment(0, 8), 'steps': [{'step': 'observe', 'text': '4 people are waiting'}]}
          ],
      'GET /reminders/call-list': (_) => [staffVisit(day: 1)],
      'GET /reminders': (_) => [
            {'id': 1, 'title': 'Can you make it?', 'status': 'scheduled', 'scheduled_for': moment(1, 9), 'asks_confirmation': true, 'push_result': null, 'patient': 'Lina Haddad', 'practitioner': 'Dr Ben Abdallah', 'starts_at': moment(2, 9), 'risk_band': 'high'}
          ],
      'GET /practitioners': (_) => [practitionerJson],
      'POST /overbooking/simulate': (_) => {
            'id': 4, 'cap': 3, 'already_open': 0, 'slots': [moment(1, 9)], 'curve': [], 'replays': 1500, //
            'policies': {'none': policy(92), 'fixed': policy(99), 'recommended': policy(80)},
            'timeline': [
              {'starts_at': moment(1, 9), 'risk': .62, 'blocked': null, 'patient': 'Lina Haddad'},
              {'starts_at': moment(1, 9, 30), 'risk': .2, 'blocked': 'urgent visit', 'patient': 'Omar Trabelsi'},
              {'starts_at': moment(1, 10), 'risk': null, 'blocked': 'empty', 'patient': null},
            ],
          },
      'GET /patients': (_) => {'total': 60, 'items': [patientJson]},
      'GET /appointments': (_) => [staffVisit(day: -9, status: 'completed')],
      'GET /schedules': (_) => [{...practitionerJson, 'user_id': null, 'rules': [for (var d = 0; d < 5; d++) {'weekday': d, 'start_time': '08:30', 'end_time': '12:30'}], 'time_off': []}],
      'GET /specialties': (_) => [specialtyJson],
      'GET /staff': (_) => [userJson('nurse')],
      'GET /settings': (_) => {'name': 'Clinique des Jasmins', 'address': '', 'phone': '', 'offer_minutes': 45, 'max_overbook_per_day': 3},
      'GET /model': (_) => {
            'version': '20261228-0800', 'algorithm': 'logistic_regression', 'rows': {'train': 9000, 'validation': 2000, 'test': 2000}, 'base_rate': .17, //
            'test': {'roc_auc': .7, 'pr_auc': .33, 'brier': .13, 'log_loss': .42, 'high_band_precision': .42, 'high_band_recall': .28},
            'candidates': [{'name': 'baseline_rate', 'selected': false, 'log_loss': .46}, {'name': 'logistic_regression', 'selected': true, 'log_loss': .42}],
            'calibration': [for (var i = 1; i < 9; i++) {'predicted': i * .05, 'observed': i * .052}],
            'importance': [{'label': 'Time between booking and visit', 'value': .02}, {'label': 'Attendance history', 'value': .01}],
            'live': [{'band': 'high', 'visits': 30, 'predicted': .4, 'observed': .38}],
          },
      'GET /audit': (_) => [
            {'id': 1, 'who': 'Lina Haddad', 'role': 'nurse', 'action': 'triage.review', 'entity': 'appointment', 'entity_id': 5, 'detail': {'estimate': 'urgent', 'final': 'soon'}, 'created_at': moment(0, 8)},
            {'id': 2, 'who': 'System', 'role': null, 'action': 'auth.refused', 'entity': 'user', 'entity_id': null, 'detail': null, 'created_at': moment(0, 8)},
          ],
    });

Future<ProviderContainer> open(WidgetTester tester, FakeServer fake, {bool signedIn = true, Size size = const Size(1440, 900), double text = 1}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  if (signedIn) await store.write('r');
  final box = ProviderContainer(overrides: [
    preferencesProvider.overrideWithValue(preferences),
    apiProvider.overrideWith((ref) => ApiClient(baseUrl: 'http://clinic.test', store: store, client: fake.client)),
  ]);
  addTearDown(box.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: box, child: const OfficeApp()));
  await tester.pumpAndSettle();
  return box;
}

Future<void> go(WidgetTester tester, ProviderContainer box, String page) async {
  box.read(routerProvider).go(page);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('each role only gets its own pages', (tester) async {
    final box = await open(tester, server('reception'));
    expect(find.text('Triage'), findsNothing);
    expect(find.text('Audit log'), findsNothing);
    await go(tester, box, '/triage');
    expect(box.read(routerProvider).routerDelegate.currentConfiguration.uri.path, '/schedule');
  });

  testWidgets('a patient account is turned away', (tester) async {
    await open(tester, server('patient'));
    expect(find.text('This space is for clinic staff'), findsOneWidget);
  });

  testWidgets('the front desk opens a visit without the questionnaire', (tester) async {
    await open(tester, server('reception'));
    await tester.tap(find.bySemanticsLabel(RegExp(r'^09:00 to 09:30, Lina Haddad')).first);
    await tester.pumpAndSettle();
    expect(find.text('No-show estimate'), findsOneWidget);
    expect(find.text('Questionnaire and summary'), findsNothing);
  });

  testWidgets('lowering an urgency level needs a note', (tester) async {
    final box = await open(tester, server('nurse', more: {'POST /appointments/{id}/intake/review': (_) => {}}));
    await go(tester, box, '/triage');
    final soon = find.widgetWithText(ChoiceChip, 'Soon');
    await tester.ensureVisible(soon);
    await tester.tap(soon);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Change to soon and save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'Called, pain is under control');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
  });

  testWidgets('a simulation opens nothing until somebody approves it', (tester) async {
    final fake = server('admin', more: {'POST /overbooking/open': (_) => {'opened': 1}});
    final box = await open(tester, fake);
    await go(tester, box, '/overbooking');
    await tester.tap(find.text('Simulate this day'));
    await tester.pumpAndSettle();
    expect(find.text('Open 1 second place'), findsOneWidget);
    expect(fake.calls, isNot(contains('POST /overbooking/open')));
    await tester.tap(find.text('Approve and open 1 place'));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('POST /overbooking/open'));
  });

  for (final (name, size, text) in const [
    ('a wide screen', Size(1440, 900), 1.0),
    ('a small laptop', Size(1024, 700), 1.0),
    ('a phone', Size(375, 760), 1.0),
    ('a laptop with large text', Size(1280, 800), 1.5),
    ('a phone with large text', Size(375, 760), 1.5),
  ]) {
    testWidgets('every page fits on $name', (tester) async {
      for (final role in ['admin', 'nurse']) {
        final box = await open(tester, server(role), size: size, text: text);
        for (final d in destinationsFor(UserRole.values.byName(role))) {
          await go(tester, box, d.path);
          expect(tester.takeException(), isNull, reason: '$role ${d.path}');
          expect(find.textContaining('No fake for'), findsNothing, reason: d.path);
        }
        if (role == 'admin') {
          await go(tester, box, '/overbooking');
          await tester.ensureVisible(find.text('Simulate this day'));
          await tester.tap(find.text('Simulate this day'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'simulation');
          await go(tester, box, '/practice');
          for (final tab in ['Team', 'Clinic', 'Practitioners']) {
            await tester.tap(find.text(tab));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: tab);
          }
          await tester.tap(find.text('Dr Mohamed-Aziz Ben Abdallah'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'schedule form');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
