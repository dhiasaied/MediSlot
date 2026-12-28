import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models.dart';
import 'api_client.dart';

const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://localhost:5400');

/// Keystore on Android, Keychain on iOS, encrypted browser storage on the web.
class SecureTokenStore implements TokenStore {
  const SecureTokenStore(this.key);
  final String key;
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null; // unreadable after a restore from backup: ask to sign in again
    }
  }

  @override
  Future<void> write(String? value) =>
      value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value);
}

/// Each app overrides this with its own storage key.
final tokenStoreProvider = Provider<TokenStore>((ref) => MemoryTokenStore());

final apiProvider = Provider<ApiClient>((ref) {
  final api = ApiClient(baseUrl: apiUrl, store: ref.watch(tokenStoreProvider));
  api.onSignedOut = () => ref.read(sessionProvider.notifier).expired();
  return api;
});

class SessionController extends AsyncNotifier<AppUser?> {
  ApiClient get _api => ref.read(apiProvider);

  @override
  Future<AppUser?> build() async {
    try {
      if (!await _api.restore()) return null;
      return AppUser.fromJson(await _api.get('/me'));
    } on ApiException {
      return null;
    }
  }

  Future<void> signIn(String email, String password) => _open('/auth/login', {'email': email, 'password': password});

  Future<void> register(Json data) => _open('/auth/register', data);

  Future<void> _open(String path, Json body) async {
    final session = await _api.post(path, body);
    await _api.keep(session);
    state = AsyncData(AppUser.fromJson(session['user']));
  }

  Future<void> reload() async => state = AsyncData(AppUser.fromJson(await _api.get('/me')));

  Future<void> signOut() async {
    try {
      await _api.post('/auth/logout');
    } on ApiException {
      // Signing out must work without a connection too.
    }
    await _api.clear();
    state = const AsyncData(null);
  }

  void expired() => state = const AsyncData(null);
}

final sessionProvider = AsyncNotifierProvider<SessionController, AppUser?>(SessionController.new);

final clinicProvider = FutureProvider<Clinic>((ref) async => Clinic.fromJson(await ref.watch(apiProvider).get('/clinic')));
