import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medislot_core/medislot_core.dart';

void main() {
  http.Response json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

  test('requests that fail together share one renewal', () async {
    var renewals = 0, valid = 'old';
    final store = MemoryTokenStore();
    final api = ApiClient(
        baseUrl: 'http://clinic.test',
        store: store,
        client: MockClient((r) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          if (r.url.path == '/api/auth/refresh') {
            renewals++;
            valid = 'new';
            return json({'access_token': 'new', 'refresh_token': 'r2'});
          }
          return r.headers['Authorization'] == 'Bearer $valid' && valid == 'new' ? json({'ok': true}) : json({'detail': 'Please sign in'}, 401);
        }));
    await api.keep({'access_token': 'old', 'refresh_token': 'r1'});
    final replies = await Future.wait([api.get('/a'), api.get('/b'), api.get('/c')]);
    expect(replies.every((r) => r['ok'] == true), isTrue);
    expect(renewals, 1);
    expect(await store.read(), 'r2');
  });

  test('a refused renewal signs out', () async {
    var signedOut = false;
    final api = ApiClient(
        baseUrl: 'http://clinic.test', store: MemoryTokenStore(), client: MockClient((_) async => json({'detail': 'Please sign in again'}, 401)))
      ..onSignedOut = () => signedOut = true;
    await api.keep({'access_token': 'a', 'refresh_token': 'r'});
    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
    expect(signedOut, isTrue);
    expect(await api.store.read(), isNull);
  });

  test('losing the connection keeps the session', () async {
    final api = ApiClient(
        baseUrl: 'http://clinic.test', store: MemoryTokenStore(), client: MockClient((r) async => throw http.ClientException('offline')));
    await api.keep({'access_token': 'a', 'refresh_token': 'r'});
    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.offline, 'offline', isTrue)));
    expect(await api.store.read(), 'r');
  });

  test('server messages reach people without technical prefixes', () async {
    final api = ApiClient(
        baseUrl: 'http://clinic.test',
        store: MemoryTokenStore(),
        client: MockClient((_) async => json({
              'detail': [
                {'msg': 'Value error, Two periods overlap on the same day'}
              ]
            }, 422)));
    await expectLater(api.post('/x'), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Two periods overlap on the same day')));
  });

  test('times stay on the clinic clock, whatever the zone of the device', () {
    expect(clock(clinicTime('2026-12-28T09:30:00+01:00')), '09:30');
    expect(relativeDay(DateTime(2026, 3, 30), now: DateTime(2026, 3, 29)), 'Tomorrow');
  });
}
