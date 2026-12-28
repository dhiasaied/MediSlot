import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.message, {this.status = 0});
  final String message;
  final int status;
  bool get offline => status == 0;
  @override
  String toString() => message;
}

/// Where the tokens live between two launches.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String? refreshToken);
}

class MemoryTokenStore implements TokenStore {
  String? _value;
  @override
  Future<String?> read() async => _value;
  @override
  Future<void> write(String? refreshToken) async => _value = refreshToken;
}

class ApiClient {
  ApiClient({required this.baseUrl, required this.store, http.Client? client}) : _http = client ?? http.Client();

  final String baseUrl;
  final TokenStore store;
  final http.Client _http;
  String? _access;
  Future<bool>? _refreshing;

  /// Called when the session cannot be renewed any more.
  void Function()? onSignedOut;

  Uri _uri(String path, Map<String, Object?>? query) {
    final values = {
      for (final e in (query ?? const {}).entries)
        if (e.value != null) e.key: '${e.value}',
    };
    final uri = Uri.parse('$baseUrl/api$path');
    return values.isEmpty ? uri : uri.replace(queryParameters: values);
  }

  Future<dynamic> get(String path, [Map<String, Object?>? query]) => _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body);
  Future<dynamic> put(String path, Object body) => _send('PUT', path, body: body);
  Future<dynamic> patch(String path, Object body) => _send('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, {Map<String, Object?>? query, Object? body}) async {
    var response = await _raw(method, _uri(path, query), body);
    if (response.statusCode == 401 && !path.startsWith('/auth/') && await _renew()) {
      response = await _raw(method, _uri(path, query), body);
    }
    if (response.statusCode == 401 && !path.startsWith('/auth/')) {
      await clear();
      onSignedOut?.call();
    }
    return _read(response);
  }

  Future<http.Response> _raw(String method, Uri uri, Object? body) async {
    final request = http.Request(method, uri);
    if (_access != null) request.headers['Authorization'] = 'Bearer $_access';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      return await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 25)));
    } on TimeoutException {
      throw const ApiException('The clinic server is slow to answer. Try again in a moment.');
    } on http.ClientException {
      throw const ApiException("Can't reach the clinic server. Check your connection and try again.");
    }
  }

  dynamic _read(http.Response response) {
    dynamic data;
    try {
      data = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (response.statusCode < 400) return data;
    final detail = data is Map ? data['detail'] : null;
    final message = switch (detail) {
      final String text => text,
      [final Map first, ...] => '${first['msg']}'.replaceFirst('Value error, ', ''),
      _ => 'Something went wrong on the server. Try again in a moment.',
    };
    throw ApiException(message, status: response.statusCode);
  }

  /// Several requests can fail at once; they all wait for the same renewal.
  Future<bool> _renew() => _refreshing ??= _doRenew().whenComplete(() => _refreshing = null);

  Future<bool> _doRenew() async {
    final token = await store.read();
    if (token == null) return false;
    try {
      await keep(_read(await _raw('POST', _uri('/auth/refresh', null), {'refresh_token': token})));
      return true;
    } on ApiException catch (e) {
      if (e.offline) rethrow;
      return false;
    }
  }

  /// Restores the previous session, if there is one.
  Future<bool> restore() => _renew();

  Future<void> keep(dynamic session) async {
    _access = session['access_token'];
    await store.write(session['refresh_token']);
  }

  Future<void> clear() async {
    _access = null;
    await store.write(null);
  }
}
