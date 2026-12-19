import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

abstract interface class LocalStore {
  Future<Session?> readSession();
  Future<void> saveSession(Session session);
  Future<void> clearSession();
  Future<LocalData> readUser(String user);
  Future<void> saveUser(String user, LocalData snapshot);
  Future<void> clearUser(String user);
}

class PlatformLocalStore implements LocalStore {
  PlatformLocalStore({
    FlutterSecureStorage? secure,
    Future<SharedPreferences>? preferences,
  })  : _secure = secure ?? const FlutterSecureStorage(),
        _preferences = preferences ?? SharedPreferences.getInstance();

  final FlutterSecureStorage _secure;
  final Future<SharedPreferences> _preferences;
  static const _sessionKey = 'channels.session.v1';

  String _userKey(String user) =>
      'channels.local.v1.${base64Url.encode(utf8.encode(user))}';

  @override
  Future<Session?> readSession() async {
    final raw = await _secure.read(key: _sessionKey);
    return raw == null ? null : Session.fromJson(jsonDecode(raw) as Json);
  }

  @override
  Future<void> saveSession(Session session) =>
      _secure.write(key: _sessionKey, value: jsonEncode(session.toJson()));

  @override
  Future<void> clearSession() => _secure.delete(key: _sessionKey);

  @override
  Future<LocalData> readUser(String user) async {
    final value = (await _preferences).getString(_userKey(user));
    return value == null ? const LocalData() : LocalData.decode(value);
  }

  @override
  Future<void> saveUser(String user, LocalData snapshot) async {
    if (!await (await _preferences)
        .setString(_userKey(user), snapshot.encode())) {
      throw StateError('saveUser');
    }
  }

  @override
  Future<void> clearUser(String user) async {
    if (!await (await _preferences).remove(_userKey(user))) {
      throw StateError('clearUser');
    }
  }
}
