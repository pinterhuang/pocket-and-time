import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'app_settings.dart';

class ApiException implements Exception {
  ApiException(this.status, this.code);
  final int status; // 0 = network error
  final String code;
  bool get isNetwork => status == 0;
  @override
  String toString() => 'ApiException($status, $code)';
}

class Profile {
  Profile(this.userId, this.nickname, this.avatarId);
  final int userId;
  final String nickname, avatarId;
}

class LbItem {
  LbItem(this.rank, this.userId, this.nickname, this.avatarId, this.value);
  final int rank, userId, value;
  final String nickname, avatarId;
}

class MyRank {
  MyRank(this.rank, this.value);
  final int? rank, value;
}

/// REST client + anonymous account (token in the OS keychain) + offline score queue.
class ApiClient extends ChangeNotifier {
  ApiClient._(this._prefs, this._queue);
  static late ApiClient instance;

  static const _tokenKey = 'pt_token';
  static const _secure = FlutterSecureStorage();
  final SharedPreferences _prefs;
  final List<Map<String, Object?>> _queue;
  String? _token;
  Profile? profile;
  bool _flushing = false;

  int get pending => _queue.length;

  static Future<ApiClient> init() async {
    final prefs = await SharedPreferences.getInstance();
    final q = [for (final e in (jsonDecode(prefs.getString('score_queue') ?? '[]') as List)) (e as Map).cast<String, Object?>()];
    final c = instance = ApiClient._(prefs, q);
    try {
      c._token = await _secure.read(key: _tokenKey);
    } catch (_) {
      c._token = prefs.getString(_tokenKey); // keychain unavailable (e.g. some simulators)
    }
    unawaited(c.flush());
    return c;
  }

  /// Paths under this app's namespace: `/apps/<app>/...`.
  static String _app(String rest) => '/apps/${AppConfig.appId}$rest';

  Uri _u(String path, [Map<String, String>? q]) {
    final base = Uri.parse('${AppConfig.apiBase}/v1$path');
    return q == null ? base : base.replace(queryParameters: q);
  }

  Future<Map<String, dynamic>> _send(String method, String path, {Map<String, Object?>? body, Map<String, String>? query, bool auth = true}) async {
    if (auth) await ensureAccount();
    final headers = {'Content-Type': 'application/json', if (_token != null) 'Authorization': 'Bearer $_token'};
    http.Response r;
    try {
      final uri = _u(path, query);
      r = await (switch (method) { 'GET' => http.get(uri, headers: headers), 'DELETE' => http.delete(uri, headers: headers), _ => http.post(uri, headers: headers, body: jsonEncode(body ?? {})) }).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw ApiException(0, 'network');
    }
    final json = r.body.isEmpty ? <String, dynamic>{} : (jsonDecode(r.body) as Map<String, dynamic>);
    if (r.statusCode >= 400) {
      if (r.statusCode == 401 && auth) {
        // Token no longer valid on the server: forget it so the next call registers again.
        _token = null;
        profile = null;
        await _saveToken(null);
      }
      throw ApiException(r.statusCode, (json['error'] ?? 'error').toString());
    }
    return json;
  }

  Future<void> _saveToken(String? t) async {
    try {
      t == null ? await _secure.delete(key: _tokenKey) : await _secure.write(key: _tokenKey, value: t);
    } catch (_) {
      t == null ? await _prefs.remove(_tokenKey) : await _prefs.setString(_tokenKey, t);
    }
  }

  Profile _profile(Map<String, dynamic> j) => Profile(j['user_id'] as int, j['nickname'] as String, j['avatar_id'] as String);

  /// Creates the anonymous account on first use (random nickname + avatar assigned by the server).
  Future<Profile> ensureAccount() async {
    if (_token != null && profile != null) return profile!;
    if (_token == null) {
      final j = await _send('POST', '/register', auth: false);
      _token = j['token'] as String;
      await _saveToken(_token);
      profile = _profile(j);
    } else {
      try {
        profile = _profile(await _send('GET', '/profile', auth: false));
      } on ApiException catch (e) {
        if (e.status != 401) rethrow;
        // Stored token is no longer known to the server: forget it and register again.
        _token = null;
        await _saveToken(null);
        return ensureAccount();
      }
    }
    notifyListeners();
    return profile!;
  }

  Future<Profile> updateProfile({String? nickname, String? avatarId}) async {
    final j = await _send('POST', '/profile', body: {'nickname': ?nickname, 'avatar_id': ?avatarId});
    profile = _profile(j);
    notifyListeners();
    return profile!;
  }

  Future<List<LbItem>> leaderboard(String game, String period, String metric, {int limit = 50, int offset = 0}) async {
    final j = await _send('GET', _app('/games/$game/boards/${AppConfig.board}/leaderboard'), query: {'period': period, 'metric': metric, 'limit': '$limit', 'offset': '$offset'}, auth: false);
    return [for (final i in j['items'] as List) LbItem(i['rank'] as int, i['user_id'] as int, i['nickname'] as String, i['avatar_id'] as String, i['value'] as int)];
  }

  Future<MyRank> myRank(String game, String period, String metric) async {
    final j = await _send('GET', _app('/games/$game/boards/${AppConfig.board}/me'), query: {'period': period, 'metric': metric});
    return MyRank(j['rank'] as int?, j['value'] as int?);
  }

  /// Sends a bug report; screenshots are JPEG/PNG bytes (server keeps max 3, <= ~900 KB each).
  Future<void> submitBug({required String message, String contact = '', String game = '', String appVer = '', String platform = '', String lang = '', List<Uint8List> screenshots = const []}) =>
      _send('POST', '/reports/bug', body: {
        'message': message, 'contact': contact, 'app': AppConfig.appId, 'game': game, 'app_ver': appVer, 'platform': platform, 'lang': lang,
        'screenshots': [for (final b in screenshots) base64Encode(b)],
      });

  /// Old device: creates a one-time transfer code (valid 10 minutes). Returns e.g. `ABCDE-FGHJK`.
  Future<String> createTransferCode() async => (await _send('POST', '/account/transfer-code'))['code'] as String;

  /// New device: swaps this device's identity for the account behind [code]. The old device is signed out by the server.
  Future<Profile> claimTransferCode(String code) async {
    final j = await _send('POST', '/account/claim', body: {'code': code}, auth: false);
    _token = j['token'] as String;
    await _saveToken(_token);
    profile = _profile(j);
    notifyListeners();
    unawaited(syncAchievements());
    return profile!;
  }

  bool _achSyncing = false, _achAgain = false;

  /// Two-way achievement sync (union, earliest unlock time wins). Failures are silent: the next trigger retries.
  /// With [createAccount] false nothing happens until this device already has an account.
  Future<void> syncAchievements({bool createAccount = true}) async {
    if (!createAccount && _token == null) return;
    if (_achSyncing) {
      _achAgain = true;
      return;
    }
    _achSyncing = true;
    try {
      do {
        _achAgain = false;
        final j = await _send('POST', _app('/achievements'), body: {'items': AppSettings.instance.unlockedTimes});
        AppSettings.instance.mergeRemote((j['items'] as Map).cast<String, dynamic>());
      } while (_achAgain);
    } on ApiException catch (e) {
      debugPrint('achievement sync failed: $e');
    } finally {
      _achSyncing = false;
    }
  }

  /// Permanently deletes this player's account and all server-side data, then forgets the token and pending runs.
  /// Data stored on the device (settings, local achievements) is not touched.
  Future<void> deleteAccount() async {
    await _send('DELETE', '/account');
    _token = null;
    profile = null;
    await _saveToken(null);
    _queue.clear();
    _persist();
  }

  Future<void> reportUser(int userId, String reason) => _send('POST', '/reports/user', body: {'user_id': userId, 'reason': reason});

  // ---- offline score queue --------------------------------------------------
  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int from, int to) => b.sublist(from, to).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
  }

  /// Queues a finished run (idempotent run_id) and tries to send everything pending.
  void submitRun(String game, String mode, int score, int durationMs) {
    if (score <= 0 || durationMs < 1000 || (mode != 'GAME_A' && mode != 'GAME_B')) return;
    _queue.add({'run_id': _uuid(), 'game': game, 'mode': mode, 'score': score, 'duration_ms': durationMs});
    _persist();
    unawaited(flush());
  }

  void _persist() {
    _prefs.setString('score_queue', jsonEncode(_queue));
    notifyListeners();
  }

  Future<void> flush() async {
    if (_flushing || _queue.isEmpty) return;
    _flushing = true;
    try {
      while (_queue.isNotEmpty) {
        try {
          final run = _queue.first;
          await _send('POST', _app('/games/${run['game']}/scores'), body: {
            'board': AppConfig.board, 'score': run['score'], 'duration_ms': run['duration_ms'], 'run_id': run['run_id'], 'client_ver': '1.0',
          });
          _queue.removeAt(0); // sent (or server says duplicate)
        } on ApiException catch (e) {
          if (e.isNetwork || e.status >= 500 || e.status == 429 || e.status == 401) break; // retry later
          _queue.removeAt(0); // server rejected this run permanently (e.g. implausible)
        }
        _persist();
      }
    } finally {
      _flushing = false;
    }
  }
}
