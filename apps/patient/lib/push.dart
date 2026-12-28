import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:medislot_core/medislot_core.dart';

/// Firebase project values, given at build time with --dart-define-from-file. Without them the app keeps
/// working and messages stay in the inbox.
const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _vapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');

class PushService {
  PushService(this._ref);
  final Ref _ref;
  bool _ready = false;

  static bool get configured => _apiKey != '' && _appId != '' && _senderId != '' && _projectId != '';

  /// Asks for permission and registers this device. [onOpen] receives the visit behind a tapped message.
  Future<bool> enable({void Function(int? visitId)? onOpen, void Function()? onMessage}) async {
    if (!configured) return false;
    try {
      if (!_ready) {
        await Firebase.initializeApp(
            options: const FirebaseOptions(
                apiKey: _apiKey, appId: _appId, messagingSenderId: _senderId, projectId: _projectId));
        FirebaseMessaging.onMessage.listen((_) => onMessage?.call());
        FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen?.call(int.tryParse('${m.data['appointment_id']}')));
        FirebaseMessaging.instance.onTokenRefresh.listen(_register);
        _ready = true;
      }
      final permission = await FirebaseMessaging.instance.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return false;
      final token = await FirebaseMessaging.instance.getToken(vapidKey: kIsWeb && _vapidKey != '' ? _vapidKey : null);
      if (token == null) return false;
      await _register(token);
      return true;
    } catch (error) {
      debugPrint('Push notifications are unavailable: $error');
      return false;
    }
  }

  Future<void> _register(String token) => _ref
      .read(apiProvider)
      .post('/devices', {'token': token, 'platform': kIsWeb ? 'web' : defaultTargetPlatform.name});
}

final pushProvider = Provider<PushService>(PushService.new);
