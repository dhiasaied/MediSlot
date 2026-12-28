import 'dart:async';

import 'package:medislot_core/medislot_core.dart';

/// Server state used by the screens. Each provider can be invalidated after a change.
final visitsProvider = FutureProvider.autoDispose<List<Visit>>(
    (ref) async => listOf(await ref.watch(apiProvider).get('/appointments'), Visit.fromJson));

final visitProvider = FutureProvider.autoDispose
    .family<Visit, int>((ref, id) async => Visit.fromJson(await ref.watch(apiProvider).get('/appointments/$id')));

/// Offers expire quickly, so this one looks again every half minute while a screen shows it.
final offersProvider = FutureProvider.autoDispose<List<Offer>>((ref) async {
  final timer = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return listOf(await ref.watch(apiProvider).get('/offers'), Offer.fromJson);
});

final waitlistProvider = FutureProvider.autoDispose<List<WaitEntry>>(
    (ref) async => listOf(await ref.watch(apiProvider).get('/waitlist'), WaitEntry.fromJson));

final noticesProvider = FutureProvider.autoDispose<List<Notice>>(
    (ref) async => listOf(await ref.watch(apiProvider).get('/notifications'), Notice.fromJson));

final specialtiesProvider = FutureProvider.autoDispose<List<Specialty>>(
    (ref) async => listOf(await ref.watch(apiProvider).get('/specialties'), Specialty.fromJson));

typedef Search = ({String text, int? specialty});

final practitionersProvider = FutureProvider.autoDispose.family<List<Practitioner>, Search>((ref, search) async {
  var gone = false;
  ref.onDispose(() => gone = true);
  await Future<void>.delayed(const Duration(milliseconds: 250)); // wait until typing pauses
  if (gone) return const [];
  return listOf(
      await ref.watch(apiProvider).get('/practitioners', {'q': search.text, 'specialty_id': search.specialty}),
      Practitioner.fromJson);
});

final slotsProvider = FutureProvider.autoDispose.family<List<DaySlots>, int>((ref, practitionerId) async {
  final clinic = await ref.watch(clinicProvider.future);
  return listOf(
      await ref.watch(apiProvider).get('/practitioners/$practitionerId/slots', {'start': isoDate(clinic.now), 'days': 21}),
      DaySlots.fromJson);
});

final profileProvider = FutureProvider.autoDispose<Patient>(
    (ref) async => Patient.fromJson((await ref.watch(apiProvider).get('/me'))['patient']));

final intakeProvider = FutureProvider.autoDispose.family<Intake, int>(
    (ref, visitId) async => Intake.fromJson(await ref.watch(apiProvider).post('/appointments/$visitId/intake')));

void refreshVisits(WidgetRef ref, [int? id]) {
  ref
    ..invalidate(visitsProvider)
    ..invalidate(offersProvider)
    ..invalidate(waitlistProvider)
    ..invalidate(noticesProvider);
  if (id != null) ref.invalidate(visitProvider(id));
}
