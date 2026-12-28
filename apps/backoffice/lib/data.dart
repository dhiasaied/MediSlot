import 'package:medislot_core/medislot_core.dart';

ApiClient _api(Ref ref) => ref.watch(apiProvider);

class BoardSlot {
  BoardSlot.fromJson(Json j)
      : raw = j['starts_at'],
        start = clinicTime(j['starts_at']),
        end = clinicTime(j['ends_at']),
        state = j['state'],
        visits = listOf(j['appointments'], Visit.fromJson);
  final String raw, state;
  final DateTime start, end;
  final List<Visit> visits;
  bool get bookable => state == 'free' || state == 'extra';
}

class Lane {
  Lane.fromJson(Json j)
      : practitioner = Practitioner.fromJson(j['practitioner']),
        slots = listOf(j['slots'], BoardSlot.fromJson);
  final Practitioner practitioner;
  final List<BoardSlot> slots;
}

class Overview {
  Overview.fromJson(Json j)
      : visits = j['today']['visits'],
        arrived = j['today']['arrived'],
        expectedMisses = (j['today']['expected_misses'] as num).toDouble(),
        highRisk = j['today']['high_risk'],
        noShowRate = (j['no_show_rate'] as num?)?.toDouble(),
        toReview = j['to_review'],
        refilled = j['refilled'],
        waiting = j['waiting'],
        toCall = j['to_call'],
        weeks = [
          for (final w in j['weeks'])
            (start: DateTime.parse(w['week']), completed: w['completed'] as int, missed: w['no_show'] as int),
        ];
  final int visits, arrived, highRisk, toReview, refilled, waiting, toCall;
  final double expectedMisses;
  final double? noShowRate;
  final List<({DateTime start, int completed, int missed})> weeks;
}

class AgentRun {
  AgentRun.fromJson(Json j)
      : id = j['id'],
        agent = j['agent'],
        trigger = j['trigger'],
        outcome = j['outcome'],
        at = clinicTime(j['created_at']),
        steps = [for (final s in j['steps']) (step: s['step'] as String, text: s['text'] as String)];
  final int id;
  final String agent, trigger, outcome;
  final DateTime at;
  final List<({String step, String text})> steps;
}

class PlannedReminder {
  PlannedReminder.fromJson(Json j)
      : title = j['title'],
        sent = j['status'] == 'sent',
        at = clinicTime(j['scheduled_for']),
        asks = j['asks_confirmation'],
        pushResult = j['push_result'],
        patient = j['patient'],
        practitioner = j['practitioner'],
        visitAt = clinicTime(j['starts_at']),
        band = j['risk_band'];
  final String title, patient, practitioner;
  final String? pushResult, band;
  final bool sent, asks;
  final DateTime at, visitAt;
}

class Rule {
  Rule(this.weekday, this.start, this.end);
  Rule.fromJson(Json j) : this(j['weekday'], j['start_time'], j['end_time']);
  final int weekday;
  final String start, end;
  Json toJson() => {'weekday': weekday, 'start_time': start, 'end_time': end};
}

class Schedule {
  Schedule.fromJson(Json j)
      : practitioner = Practitioner.fromJson(j),
        userId = j['user_id'],
        rules = listOf(j['rules'], Rule.fromJson),
        timeOff = [
          for (final t in j['time_off'])
            (id: t['id'] as int, start: clinicTime(t['starts_at']), end: clinicTime(t['ends_at']), reason: t['reason'] as String),
        ];
  final Practitioner practitioner;
  final int? userId;
  final List<Rule> rules;
  final List<({int id, DateTime start, DateTime end, String reason})> timeOff;
}

final dayProvider = StateProvider<DateTime>((ref) => dateOnly(DateTime.now()));

final boardProvider = FutureProvider.autoDispose.family<List<Lane>, DateTime>((ref, day) async =>
    listOf((await _api(ref).get('/board', {'day': isoDate(day)}))['lanes'], Lane.fromJson));

final overviewProvider = FutureProvider.autoDispose<Overview>((ref) async => Overview.fromJson(await _api(ref).get('/overview')));

final triageProvider =
    FutureProvider.autoDispose<List<Visit>>((ref) async => listOf(await _api(ref).get('/triage'), Visit.fromJson));

final intakeProvider = FutureProvider.autoDispose
    .family<Intake, int>((ref, id) async => Intake.fromJson(await _api(ref).get('/appointments/$id/intake')));

final entriesProvider =
    FutureProvider.autoDispose<List<WaitEntry>>((ref) async => listOf(await _api(ref).get('/waitlist'), WaitEntry.fromJson));

final offersProvider =
    FutureProvider.autoDispose<List<Offer>>((ref) async => listOf(await _api(ref).get('/offers'), Offer.fromJson));

final runsProvider = FutureProvider.autoDispose<List<AgentRun>>(
    (ref) async => listOf(await _api(ref).get('/agents/runs'), AgentRun.fromJson));

final callListProvider = FutureProvider.autoDispose<List<Visit>>(
    (ref) async => listOf(await _api(ref).get('/reminders/call-list'), Visit.fromJson));

final remindersProvider = FutureProvider.autoDispose<List<PlannedReminder>>(
    (ref) async => listOf(await _api(ref).get('/reminders'), PlannedReminder.fromJson));

typedef PatientSearch = ({String text, int page});
const patientsPerPage = 25;

final patientsProvider = FutureProvider.autoDispose.family<({int total, List<Patient> items}), PatientSearch>((ref, s) async {
  var gone = false;
  ref.onDispose(() => gone = true);
  await Future<void>.delayed(const Duration(milliseconds: 250));
  if (gone) return (total: 0, items: const <Patient>[]);
  final j = await _api(ref).get('/patients', {'q': s.text, 'limit': patientsPerPage, 'offset': s.page * patientsPerPage});
  return (total: j['total'] as int, items: listOf(j['items'], Patient.fromJson));
});

final patientVisitsProvider = FutureProvider.autoDispose.family<List<Visit>, int>(
    (ref, id) async => listOf(await _api(ref).get('/appointments', {'patient_id': id}), Visit.fromJson));

final practitionersProvider = FutureProvider.autoDispose<List<Practitioner>>(
    (ref) async => listOf(await _api(ref).get('/practitioners'), Practitioner.fromJson));

final slotsProvider = FutureProvider.autoDispose.family<List<DaySlots>, ({int practitioner, DateTime from})>((ref, k) async =>
    listOf(await _api(ref).get('/practitioners/${k.practitioner}/slots', {'start': isoDate(k.from), 'days': 14}), DaySlots.fromJson));

final specialtiesProvider = FutureProvider.autoDispose<List<Specialty>>(
    (ref) async => listOf(await _api(ref).get('/specialties'), Specialty.fromJson));

final schedulesProvider = FutureProvider.autoDispose<List<Schedule>>(
    (ref) async => listOf(await _api(ref).get('/schedules'), Schedule.fromJson));

final staffProvider =
    FutureProvider.autoDispose<List<AppUser>>((ref) async => listOf(await _api(ref).get('/staff'), AppUser.fromJson));

final settingsProvider = FutureProvider.autoDispose<Json>((ref) async => await _api(ref).get('/settings') as Json);
final modelProvider = FutureProvider.autoDispose<Json>((ref) async => await _api(ref).get('/model') as Json);
final auditProvider = FutureProvider.autoDispose<List<Json>>((ref) async => List<Json>.from(await _api(ref).get('/audit')));

/// After any change to a visit, everything that shows visits is read again.
void refreshCare(WidgetRef ref) {
  ref
    ..invalidate(boardProvider)
    ..invalidate(overviewProvider)
    ..invalidate(triageProvider)
    ..invalidate(entriesProvider)
    ..invalidate(offersProvider)
    ..invalidate(runsProvider)
    ..invalidate(callListProvider)
    ..invalidate(remindersProvider)
    ..invalidate(patientVisitsProvider)
    ..invalidate(slotsProvider);
}
