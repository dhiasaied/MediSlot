import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medislot_core/medislot_core.dart';
import 'package:medislot_core/testing.dart';
import 'package:medislot_patient/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

Json question(String key, String kind, String prompt, List<String> options) =>
    {'key': key, 'kind': kind, 'prompt': prompt, 'hint': 'For example: knee pain since Sunday', 'optional': false, 'options': options};

Json intake(Json? next, {String status = 'in_progress'}) => {
      'id': 1, 'status': status, 'appointment_id': 5, 'question': next, //
      'messages': [
        {'from': 'assistant', 'text': "Hello. I'm the MediSlot assistant, an automated helper."},
        {'from': 'assistant', 'text': next?['prompt'] ?? 'Thank you.'},
      ],
    };

FakeServer server({Map<String, Handler> more = const {}}) => FakeServer({
      ...more,
      'GET /clinic': (_) => clinicJson(),
      'POST /auth/refresh': (_) => {'access_token': 'a', 'refresh_token': 'r', 'user': userJson('patient')},
      'POST /auth/login': (_) => {'access_token': 'a', 'refresh_token': 'r', 'user': userJson('patient')},
      'GET /me': (_) => userJson('patient'),
      'GET /appointments': (_) => [visitJson(), visitJson(id: 6, day: -20, status: 'completed')],
      'GET /appointments/{id}': (_) => visitJson(),
      'POST /appointments/{id}/intake': (_) => intake(question('red_flags', 'multi', 'Do you have any of these right now?',
          ['Chest pain or pressure', 'Sudden weakness, drooping face or trouble speaking', 'None of these'])),
      'GET /offers': (_) => [
            {'id': 2, 'entry_id': 3, 'starts_at': moment(1, 9), 'ends_at': moment(1, 9, 30), 'status': 'pending', 'expires_at': moment(0, 23), 'seconds_left': 1800, 'practitioner': practitionerJson}
          ],
      'GET /waitlist': (_) => [
            {'id': 3, 'specialty': specialtyJson, 'status': 'waiting', 'day_part': 'morning', 'practitioner': practitionerJson, 'auto_book': true, 'earliest': moment(0, 0).substring(0, 10), 'latest': moment(20, 0).substring(0, 10), 'created_at': moment(-2, 9), 'appointment_id': null}
          ],
      'GET /notifications': (_) => [
            {'id': 1, 'kind': 'reminder', 'title': 'Can you make it?', 'body': 'Dr Ben Abdallah, Monday at 09:00. Confirm, move or cancel in one tap.', 'asks_confirmation': true, 'appointment_id': 5, 'sent_at': moment(0, 8), 'read': false}
          ],
      'GET /specialties': (_) => [specialtyJson],
      'GET /practitioners': (_) => [practitionerJson],
      'GET /practitioners/{id}/slots': (_) => slotDays(),
    });

Future<ProviderContainer> open(WidgetTester tester, FakeServer fake, {bool signedIn = true, Size size = const Size(390, 844), double text = 1}) async {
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
    apiProvider.overrideWith((ref) {
      final api = ApiClient(baseUrl: 'http://clinic.test', store: store, client: fake.client);
      api.onSignedOut = () => ref.read(sessionProvider.notifier).expired();
      return api;
    }),
  ]);
  await tester.pumpWidget(UncontrolledProviderScope(container: box, child: const PatientApp()));
  await settle(tester);
  return box;
}

/// Closes the app inside the test, so its refresh timers end with it.
Future<void> close(WidgetTester tester, ProviderContainer box) async {
  await tester.pumpWidget(const SizedBox());
  box.dispose();
}

/// The countdown of an offer never stops, so pumpAndSettle would wait for ever.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('signing in opens the next visit', (tester) async {
    final fake = server();
    final box = await open(tester, fake, signedIn: false);
    await tester.tap(find.text('I already have one'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), 'patient@medislot.example');
    await tester.enterText(find.byType(TextFormField).at(1), 'medislot-demo');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('Hello Lina'), findsOneWidget);
    expect(find.text('An earlier time opened'), findsOneWidget);
    await close(tester, box);
  });

  testWidgets('booking sends the chosen slot', (tester) async {
    Json? sent;
    final fake = server(more: {
      'POST /appointments': (r) {
        sent = Uri.splitQueryString(r.url.query).cast<String, dynamic>()..['body'] = r.body;
        return visitJson(id: 9);
      }
    });
    final box = await open(tester, fake);
    box.read(routerProvider).go('/book/1');
    await settle(tester);
    await tester.tap(find.text('09:00').first);
    await settle(tester);
    await tester.ensureVisible(find.text('Book this time'));
    await tester.tap(find.text('Book this time'));
    await settle(tester);
    expect(sent!['body'], contains('T09:00:00+01:00'));
    expect(find.text('Prepare the visit'), findsOneWidget);
    await close(tester, box);
  });

  testWidgets('a lost race explains itself and offers fresh times', (tester) async {
    final fake = server(more: {'POST /appointments': (_) => refusal(409, 'Someone just took this time. Please choose another one.')});
    final box = await open(tester, fake);
    box.read(routerProvider).go('/book/1');
    await settle(tester);
    await tester.tap(find.text('09:00').first);
    await settle(tester);
    await tester.ensureVisible(find.text('Book this time'));
    await tester.tap(find.text('Book this time'));
    await settle(tester);
    expect(find.textContaining('Someone just took this time'), findsOneWidget);
    expect(fake.calls.where((c) => c.endsWith('/slots')).length, greaterThan(1));
    await close(tester, box);
  });

  testWidgets('patients never see a no-show estimate or an urgency level', (tester) async {
    final box = await open(tester, server(more: {'GET /appointments/{id}': (_) => visitJson(intake: {'id': 1, 'status': 'completed'})}));
    box.read(routerProvider).go('/visit/5');
    await settle(tester);
    for (final word in ['no-show', 'risk', 'Urgent', 'Routine']) {
      expect(find.textContaining(RegExp(word, caseSensitive: false)), findsNothing, reason: word);
    }
    await close(tester, box);
  });

  testWidgets('turning the colour ring repaints the app and is remembered', (tester) async {
    final box = await open(tester, server());
    final before = Theme.of(tester.element(find.text('Hello Lina'))).colorScheme.primary;
    box.read(themeProvider.notifier).apply(box.read(themeProvider).copyWith(hue: 20));
    await settle(tester);
    expect(Theme.of(tester.element(find.text('Hello Lina'))).colorScheme.primary, isNot(before));
    expect(box.read(preferencesProvider).getDouble('theme.hue'), 20);
    await close(tester, box);
  });

  const pages = ['/home', '/find', '/visits', '/profile', '/book/1', '/visit/5', '/visit/5/move', '/visit/5/questions', '/inbox', '/waitlist', '/waitlist/join', '/appearance', '/details', '/privacy'];
  for (final (name, size, text) in const [
    ('a small phone', Size(320, 568), 1.0),
    ('a phone with large text', Size(390, 844), 1.6),
    ('a tablet', Size(834, 1112), 1.0),
  ]) {
    testWidgets('every page fits on $name', (tester) async {
      final box = await open(tester, server(), size: size, text: text);
      for (final page in pages) {
        box.read(routerProvider).go(page);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: page);
        expect(find.textContaining('No fake for'), findsNothing, reason: page);
      }
      await close(tester, box);
    });
    testWidgets('the welcome pages fit on $name', (tester) async {
      final box = await open(tester, server(), signedIn: false, size: size, text: text);
      for (final page in ['/welcome', '/welcome/sign-in', '/welcome/register']) {
        box.read(routerProvider).go(page);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: page);
      }
      await close(tester, box);
    });
  }
}
