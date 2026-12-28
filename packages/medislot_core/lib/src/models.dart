import 'format.dart';

typedef Json = Map<String, dynamic>;

List<T> listOf<T>(dynamic value, T Function(Json) make) => [for (final v in value as List) make(v as Json)];

enum UserRole { patient, reception, nurse, doctor, admin }

class AppUser {
  AppUser.fromJson(Json j)
      : id = j['id'],
        email = j['email'],
        fullName = j['full_name'],
        role = UserRole.values.byName(j['role']),
        isActive = j['is_active'];
  final int id;
  final String email, fullName;
  final UserRole role;
  final bool isActive;
  bool get clinical => role == UserRole.nurse || role == UserRole.doctor;
  bool get desk => role == UserRole.reception || role == UserRole.nurse || role == UserRole.admin;
}

class Specialty {
  Specialty.fromJson(Json j)
      : id = j['id'],
        name = j['name'],
        description = j['description'],
        icon = j['icon'];
  final int id;
  final String name, description, icon;
}

class Practitioner {
  Practitioner.fromJson(Json j)
      : id = j['id'],
        fullName = j['full_name'],
        bio = j['bio'],
        room = j['room'],
        slotMinutes = j['slot_minutes'],
        isActive = j['is_active'],
        specialty = Specialty.fromJson(j['specialty']),
        nextFree = j['next_free'] == null ? null : clinicTime(j['next_free']);
  final int id, slotMinutes;
  final String fullName, bio, room;
  final bool isActive;
  final Specialty specialty;
  final DateTime? nextFree;
}

class Patient {
  Patient.fromJson(Json j)
      : id = j['id'],
        fullName = j['full_name'],
        birthDate = DateTime.parse(j['birth_date']),
        phone = j['phone'],
        distanceKm = (j['distance_km'] as num).toDouble(),
        remindersEnabled = j['reminders_enabled'],
        hasAccount = j['has_account'],
        visits = j['visits'] ?? 0,
        missed = j['missed'] ?? 0;
  final int id, visits, missed;
  final String fullName, phone;
  final DateTime birthDate;
  final double distanceKm;
  final bool remindersEnabled, hasAccount;

  int ageOn(DateTime day) {
    final years = day.year - birthDate.year;
    final before = day.month < birthDate.month || (day.month == birthDate.month && day.day < birthDate.day);
    return before ? years - 1 : years;
  }
}

class Slot {
  Slot.fromJson(Json j)
      : raw = j['starts_at'],
        start = clinicTime(j['starts_at']),
        end = clinicTime(j['ends_at']),
        available = j['available'];

  /// Sent back to the server untouched, with its offset.
  final String raw;
  final DateTime start, end;
  final bool available;
}

class DaySlots {
  DaySlots.fromJson(Json j)
      : date = DateTime.parse(j['date']),
        open = j['open'],
        slots = listOf(j['slots'], Slot.fromJson);
  final DateTime date;
  final bool open;
  final List<Slot> slots;
  int get free => slots.where((s) => s.available).length;
}

enum VisitStatus {
  booked('Booked'),
  confirmed('Confirmed'),
  arrived('Arrived'),
  completed('Completed'),
  noShow('Missed'),
  cancelled('Cancelled');

  const VisitStatus(this.label);
  final String label;
  static VisitStatus parse(String s) => s == 'no_show' ? noShow : values.byName(s);
  bool get open => this == booked || this == confirmed;
}

enum Urgency {
  routine('Routine'),
  soon('Soon'),
  urgent('Urgent'),
  emergency('Emergency');

  const Urgency(this.label);
  final String label;
}

Urgency? urgencyOf(dynamic v) => v == null ? null : Urgency.values.byName(v);

class IntakeState {
  IntakeState.fromJson(Json j)
      : status = j['status'],
        urgency = urgencyOf(j['urgency']),
        overridden = j['overridden'] ?? false,
        needsHuman = j['needs_human'] ?? false,
        reviewed = j['reviewed'] ?? false;
  final String status;
  final Urgency? urgency;
  final bool overridden, needsHuman, reviewed;
  bool get inProgress => status == 'in_progress';
}

class RiskFactor {
  RiskFactor.fromJson(Json j)
      : label = j['label'],
        effect = (j['effect'] as num).toDouble();
  final String label;
  final double effect;
}

class Visit {
  Visit.fromJson(Json j)
      : id = j['id'],
        start = clinicTime(j['starts_at']),
        end = clinicTime(j['ends_at']),
        status = VisitStatus.parse(j['status']),
        visitType = j['visit_type'],
        practitioner = Practitioner.fromJson(j['practitioner']),
        intake = j['intake'] == null ? null : IntakeState.fromJson(j['intake']),
        reschedules = j['reschedules'],
        patient = j['patient'] == null ? null : Patient.fromJson(j['patient']),
        isOverbook = j['is_overbook'] ?? false,
        risk = (j['risk'] as num?)?.toDouble(),
        riskBand = j['risk_band'],
        riskFactors = j['risk_factors'] == null ? const [] : listOf(j['risk_factors'], RiskFactor.fromJson),
        reason = j['reason'],
        confidence = (j['confidence'] as num?)?.toDouble();
  final int id, reschedules;
  final DateTime start, end;
  final VisitStatus status;
  final String visitType;
  final Practitioner practitioner;
  final IntakeState? intake;
  final Patient? patient;
  final bool isOverbook;
  final double? risk, confidence;
  final String? riskBand, reason;
  final List<RiskFactor> riskFactors;
}

class WaitEntry {
  WaitEntry.fromJson(Json j)
      : id = j['id'],
        specialty = Specialty.fromJson(j['specialty']),
        practitioner = j['practitioner'] == null ? null : Practitioner.fromJson(j['practitioner']),
        status = j['status'],
        dayPart = j['day_part'],
        autoBook = j['auto_book'],
        earliest = DateTime.parse(j['earliest']),
        latest = DateTime.parse(j['latest']),
        createdAt = clinicTime(j['created_at']),
        appointmentId = j['appointment_id'],
        patient = j['patient'] == null ? null : Patient.fromJson(j['patient']),
        priority = j['priority'] ?? 0;
  final int id, priority;
  final int? appointmentId;
  final Specialty specialty;
  final Practitioner? practitioner;
  final String status, dayPart;
  final bool autoBook;
  final DateTime earliest, latest, createdAt;
  final Patient? patient;
}

class Offer {
  Offer.fromJson(Json j)
      : id = j['id'],
        start = clinicTime(j['starts_at']),
        status = j['status'],
        expiresAt = clinicTime(j['expires_at']),
        closesAt = DateTime.now().add(Duration(seconds: j['seconds_left'])),
        practitioner = Practitioner.fromJson(j['practitioner']),
        patient = j['patient'] == null ? null : Patient.fromJson(j['patient']);
  final int id;
  final DateTime start, expiresAt;

  /// Same moment as [expiresAt] on the device clock, used by the countdown.
  final DateTime closesAt;
  final String status;
  final Practitioner practitioner;
  final Patient? patient;
}

class Notice {
  Notice.fromJson(Json j)
      : id = j['id'],
        kind = j['kind'],
        title = j['title'],
        body = j['body'],
        asksConfirmation = j['asks_confirmation'],
        appointmentId = j['appointment_id'],
        sentAt = clinicTime(j['sent_at']),
        read = j['read'];
  final int id;
  final int? appointmentId;
  final String kind, title, body;
  final bool asksConfirmation, read;
  final DateTime sentAt;
}

class Question {
  Question.fromJson(Json j)
      : key = j['key'],
        kind = j['kind'],
        prompt = j['prompt'],
        hint = j['hint'],
        optional = j['optional'],
        options = List<String>.from(j['options']);
  final String key, kind, prompt, hint;
  final bool optional;
  final List<String> options;
}

class ChatLine {
  ChatLine.fromJson(Json j)
      : fromPatient = j['from'] == 'patient',
        text = j['text'];
  final bool fromPatient;
  final String text;
}

class SummarySection {
  SummarySection.fromJson(Json j)
      : title = j['title'],
        lines = [for (final l in j['lines']) (text: l['text'] as String, source: l['source'] as String)];
  final String title;
  final List<({String text, String source})> lines;
}

class Intake {
  Intake.fromJson(Json j)
      : state = IntakeState.fromJson(j),
        appointmentId = j['appointment_id'],
        messages = listOf(j['messages'], ChatLine.fromJson),
        question = j['question'] == null ? null : Question.fromJson(j['question']),
        estimate = urgencyOf(j['estimate']),
        finalUrgency = urgencyOf(j['final_urgency']),
        confidence = (j['confidence'] as num?)?.toDouble(),
        reasons = List<String>.from(j['reasons'] ?? const []),
        sections = j['summary'] == null ? const [] : listOf(j['summary']['sections'], SummarySection.fromJson),
        missing = j['summary'] == null ? const [] : List<String>.from(j['summary']['missing']),
        summaryNotice = j['summary']?['notice'],
        note = j['note'],
        reviewer = j['reviewer'],
        reviewedAt = j['reviewed_at'] == null ? null : clinicTime(j['reviewed_at']),
        visit = j['appointment'] == null ? null : Visit.fromJson(j['appointment']);
  final IntakeState state;
  final int appointmentId;
  final List<ChatLine> messages;
  final Question? question;
  final Urgency? estimate, finalUrgency;
  final double? confidence;
  final List<String> reasons, missing;
  final List<SummarySection> sections;
  final String? summaryNotice, note, reviewer;
  final DateTime? reviewedAt;
  final Visit? visit;
}

class Clinic {
  Clinic.fromJson(Json j)
      : name = j['name'],
        address = j['address'],
        phone = j['phone'],
        now = clinicTime(j['now']),
        emergencyNumber = j['emergency_number'];
  final String name, address, phone, emergencyNumber;
  final DateTime now;
}
