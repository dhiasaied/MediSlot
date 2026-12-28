/// A small in-memory clinic server for widget tests.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'medislot_core.dart';

typedef Handler = Object? Function(http.Request request);

class FakeServer {
  /// Keys look like "GET /appointments"; the longest matching key wins.
  FakeServer(this.routes);
  final Map<String, Handler> routes;
  final calls = <String>[];

  late final http.Client client = MockClient((request) async {
    final path = '${request.method} ${request.url.path.replaceFirst('/api', '')}';
    calls.add(path);
    final keys = routes.keys.where((k) => RegExp('^${k.replaceAll('{id}', r'\d+')}\$').hasMatch(path));
    if (keys.isEmpty) return http.Response(jsonEncode({'detail': 'No fake for $path'}), 404);
    final reply = routes[keys.first]!(request);
    if (reply is http.Response) return reply;
    return http.Response.bytes(utf8.encode(jsonEncode(reply)), reply == null ? 204 : 200);
  });
}

http.Response refusal(int status, String message) => http.Response(jsonEncode({'detail': message}), status);

/// Real letter shapes, so overflow checks mean something.
Future<void> loadFonts() async {
  final loader = FontLoader('packages/medislot_core/Atkinson');
  for (final weight in const [400, 500, 600, 700]) {
    loader.addFont(rootBundle.load('packages/medislot_core/assets/fonts/Atkinson-$weight.ttf'));
  }
  await loader.load();
}

String moment(int days, int hour, [int minute = 0]) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day + days, hour, minute);
  return '${isoDate(d)}T${clock(d)}:00+01:00';
}

const specialtyJson = {'id': 1, 'name': 'Obstetrics and gynaecology', 'description': 'Pregnancy and women\'s health', 'icon': 'general'};

final Json practitionerJson = {
  'id': 1, 'full_name': 'Dr Mohamed-Aziz Ben Abdallah', 'bio': 'Sees adults and teenagers, with time for questions.', //
  'room': 'Room 12', 'slot_minutes': 30, 'is_active': true, 'specialty': specialtyJson, 'next_free': moment(1, 9),
};

final Json patientJson = {
  'id': 7, 'full_name': 'Lina Haddad', 'birth_date': '1990-05-01', 'phone': '+216 00 000 000', 'distance_km': 6.0, //
  'reminders_enabled': true, 'has_account': true, 'visits': 6, 'missed': 1,
};

Json userJson(String role) =>
    {'id': 3, 'email': '$role@medislot.example', 'full_name': 'Lina Haddad', 'role': role, 'is_active': true, 'patient': role == 'patient' ? patientJson : null};

Json visitJson({int id = 5, int day = 2, int hour = 9, String status = 'booked', bool staff = false, Json? intake}) => {
      'id': id, 'starts_at': moment(day, hour), 'ends_at': moment(day, hour, 30), 'status': status, 'visit_type': 'follow_up', //
      'practitioner': practitionerJson, 'intake': intake, 'reschedules': 0,
      if (staff) ...{
        'patient': patientJson, 'is_overbook': false, 'source': 'patient', 'risk': .41, 'risk_band': 'high', 'model_version': 'test', //
        'risk_factors': [{'feature': 'lead_days', 'label': 'Time between booking and visit', 'effect': .12}, {'feature': 'age', 'label': 'Age group', 'effect': -.03}],
      },
    };

List<Json> slotDays() => [
      for (var d = 0; d < 14; d++)
        {
          'date': moment(d, 0).substring(0, 10), 'open': d % 7 != 6, //
          'slots': d % 7 == 6 ? [] : [for (final h in const [9, 10, 11, 14, 15, 16]) {'starts_at': moment(d, h), 'ends_at': moment(d, h, 30), 'available': d > 0 && h != 10}],
        },
    ];

Json clinicJson() => {
      'name': 'Clinique des Jasmins', 'address': '12 Example Street, Tunis', 'phone': '+216 00 000 000', 'now': moment(0, 8), //
      'timezone': 'Africa/Tunis', 'emergency_number': '190',
    };
