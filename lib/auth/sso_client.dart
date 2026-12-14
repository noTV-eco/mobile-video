import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/video_models.dart';

abstract class CookieStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureCookieStore implements CookieStore {
  SecureCookieStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'noemt_sso_cookie';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemoryCookieStore implements CookieStore {
  String? _val;
  @override
  Future<String?> read() async => _val;
  @override
  Future<void> write(String value) async => _val = value;
  @override
  Future<void> clear() async => _val = null;
}

class SessionInfo {
  const SessionInfo({
    required this.authenticated,
    this.email,
    this.displayName,
    this.language,
    this.userKey,
    this.offline = false,
  });

  final bool authenticated;
  final String? email;
  final String? displayName;
  final String? language;
  final String? userKey;

  /// Signed in, but the server could not be reached: the last known session (offline downloads keep working).
  final bool offline;
}

sealed class LoginResult {
  const LoginResult();
}

class LoginSuccess extends LoginResult {
  const LoginSuccess(this.session);
  final SessionInfo session;
}

class LoginNeeds2fa extends LoginResult {
  const LoginNeeds2fa();
}

class LoginError extends LoginResult {
  const LoginError(this.message);
  final String message;
}

/// Splits a comma-joined HTTP `Set-Cookie` header without breaking on `Expires=Mon, 07 Dec ...`.
List<String> splitSetCookieHeader(String raw) {
  final parts = <String>[];
  var start = 0;
  var i = 0;
  while (i < raw.length) {
    if (raw[i] == ',') {
      final after = raw.substring(i + 1).trimLeft();
      // A new cookie starts with `<name>=`, whereas an Expires date starts with `07 Dec...`.
      if (RegExp(r'^[A-Za-z0-9_.-]+=').hasMatch(after)) {
        parts.add(raw.substring(start, i).trim());
        start = i + 1;
      }
    }
    i++;
  }
  final tail = raw.substring(start).trim();
  if (tail.isNotEmpty) parts.add(tail);
  return parts;
}

class SsoClient {
  SsoClient({http.Client? httpClient, CookieStore? store})
      : _http = httpClient ?? http.Client(),
        _store = store ?? SecureCookieStore();

  final http.Client _http;
  final CookieStore _store;
  String? _cookie;
  String? _pending2faCookie;

  String? get cookie => _cookie;
  String? get pending2faCookie => _pending2faCookie;

  Future<String?> loadCookie() async {
    _cookie = await _store.read();
    return _cookie;
  }

  Map<String, String> authHeaders([Map<String, String>? extra]) {
    final h = <String, String>{...?extra};
    if (_cookie != null && _cookie!.isNotEmpty) {
      h['Cookie'] = 'noemt_sso=$_cookie';
      h['X-SSO-Cookie'] = _cookie!;
    }
    return h;
  }

  /// Headers for state-changing requests (POST/DELETE/PUT) to media.noemt.dev.
  /// Both `video` and `music` enforce Origin == https://media.noemt.dev for cookie-authenticated writes.
  Map<String, String> mutatingMediaHeaders([Map<String, String>? extra]) {
    return authHeaders({
      'Origin': kMediaOrigin,
      ...?extra,
    });
  }

  void _captureCookies(http.BaseResponse resp) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    for (final entry in splitSetCookieHeader(raw)) {
      final lower = entry.toLowerCase();
      final isCleared = lower.contains('max-age=0');
      final firstPair = entry.split(';').first.trim();
      final eq = firstPair.indexOf('=');
      if (eq <= 0) continue;
      final name = firstPair.substring(0, eq).trim();
      final value = firstPair.substring(eq + 1).trim();
      if (name == 'noemt_sso') {
        if (isCleared || value.isEmpty) {
          _cookie = null;
        } else {
          _cookie = value;
        }
      } else if (name == 'noemt_2fa_pending') {
        if (isCleared || value.isEmpty) {
          _pending2faCookie = null;
        } else {
          _pending2faCookie = value;
        }
      }
    }
  }

  Future<void> _persistCookie() async {
    if (_cookie != null && _cookie!.isNotEmpty) {
      await _store.write(_cookie!);
    }
  }

  Future<SessionInfo> checkSession() async {
    if (_cookie == null || _cookie!.isEmpty) {
      await loadCookie();
    }
    if (_cookie == null || _cookie!.isEmpty) {
      return const SessionInfo(authenticated: false);
    }
    final http.Response r;
    try {
      r = await _http
          .get(Uri.parse('$kMediaOrigin/app/api/session'), headers: authHeaders())
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return _offlineSession();
    }
    if (r.statusCode >= 500) return _offlineSession();
    if (r.statusCode != 200) {
      return const SessionInfo(authenticated: false);
    }
    final d = jsonDecode(r.body) as Map<String, dynamic>;
    final rawLang = d['language']?.toString().toLowerCase();
    final lang = (rawLang == 'ru' || rawLang == 'en' || rawLang == 'de') ? rawLang : null;
    final session = SessionInfo(
      authenticated: d['authenticated'] == true,
      email: d['email']?.toString(),
      displayName: d['displayName']?.toString(),
      language: lang,
      userKey: d['userKey']?.toString(),
    );
    if (session.authenticated) await _rememberSession(session);
    return session;
  }

  static const _lastSessionKey = 'noemt_last_session';

  /// Remembers who was signed in, for starting offline.
  Future<void> _rememberSession(SessionInfo s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _lastSessionKey,
        jsonEncode({'email': s.email, 'displayName': s.displayName, 'language': s.language, 'userKey': s.userKey}),
      );
    } catch (_) {}
  }

  /// The server is unreachable but a cookie is stored: stay signed in with the last known session
  /// (like the iOS app). A real sign-out (401/403) still ends the session.
  Future<SessionInfo> _offlineSession() async {
    Map<String, dynamic> d = const {};
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_lastSessionKey);
      if (raw != null) d = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    return SessionInfo(
      authenticated: true,
      offline: true,
      email: d['email']?.toString(),
      displayName: d['displayName']?.toString(),
      language: d['language']?.toString(),
      userKey: d['userKey']?.toString(),
    );
  }

  Future<LoginResult> login(String email, String password) async {
    _pending2faCookie = null;
    final r = await _http
        .post(
          Uri.parse('$kAccountOrigin/sso/login'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Origin': kAccountOrigin,
          },
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 25));
    _captureCookies(r);
    await _persistCookie();
    Map<String, dynamic> body = {};
    try {
      final parsed = jsonDecode(r.body);
      if (parsed is Map<String, dynamic>) body = parsed;
    } catch (_) {}
    if (r.statusCode >= 400) {
      return LoginError((body['error'] ?? body['detail'] ?? 'Sign in failed (${r.statusCode})').toString());
    }
    if (body['requires2fa'] == true) {
      return const LoginNeeds2fa();
    }
    final session = await checkSession();
    if (session.authenticated) return LoginSuccess(session);
    return LoginError((body['error'] ?? 'No session cookie returned').toString());
  }

  Future<LoginResult> verify2fa(String code) async {
    final cookies = <String>[];
    if (_pending2faCookie != null && _pending2faCookie!.isNotEmpty) {
      cookies.add('noemt_2fa_pending=$_pending2faCookie');
    }
    if (_cookie != null && _cookie!.isNotEmpty) {
      cookies.add('noemt_sso=$_cookie');
    }
    final headers = <String, String>{
      'Content-Type': 'application/x-www-form-urlencoded',
      'Origin': kAccountOrigin,
      if (cookies.isNotEmpty) 'Cookie': cookies.join('; '),
    };
    final req = http.Request('POST', Uri.parse('$kAccountOrigin/sso/2fa'))
      ..followRedirects = false
      ..headers.addAll(headers)
      ..bodyFields = {'code': code.trim()};
    final streamed = await _http.send(req).timeout(const Duration(seconds: 25));
    final resp = await http.Response.fromStream(streamed);
    _captureCookies(resp);
    await _persistCookie();
    final loc = resp.headers['location'] ?? '';
    if (loc.contains('error=')) {
      final err = Uri.decodeComponent(loc.split('error=').last.split('&').first);
      return LoginError(err);
    }
    final session = await checkSession();
    if (session.authenticated) {
      _pending2faCookie = null;
      return LoginSuccess(session);
    }
    return const LoginError('2FA verification failed');
  }

  Future<LoginResult> loginWithCookie(String value) async {
    var cleaned = value.trim();
    if (cleaned.startsWith('noemt_sso=')) {
      cleaned = cleaned.substring('noemt_sso='.length).split(';').first.trim();
    }
    if (cleaned.isEmpty) {
      return const LoginError('Invalid or expired session cookie');
    }
    _cookie = cleaned;
    await _persistCookie();
    final session = await checkSession();
    if (session.authenticated) return LoginSuccess(session);
    await logout();
    return const LoginError('Invalid or expired session cookie');
  }

  void clearPending2fa() {
    _pending2faCookie = null;
  }

  Future<void> logout() async {
    if (_cookie != null && _cookie!.isNotEmpty) {
      try {
        await _http
            .post(
              Uri.parse('$kMediaOrigin/app/api/logout'),
              headers: mutatingMediaHeaders({'Content-Type': 'application/json'}),
              body: '{}',
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    _cookie = null;
    _pending2faCookie = null;
    await _store.clear();
  }
}
