import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Needs a running backend: API_BASE is read from --dart-define (default http://127.0.0.1:8099/api).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('register, queue a run, flush, read the board', () async {
    HttpOverrides.global = null; // allow real sockets in flutter test
    SharedPreferences.setMockInitialValues({});
    final api = await ApiClient.init();
    final p = await api.ensureAccount();
    expect(p.nickname, startsWith('Player-'));

    api.submitRun('maze', 'GAME_A', 120, 90000);
    api.submitRun('maze', 'TRAINING', 50, 90000); // ignored: not a real run
    api.submitRun('maze', 'GAME_B', 0, 90000); // ignored: zero score
    expect(api.pending, 1);
    for (var i = 0; i < 50 && api.pending > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100)); // submitRun already started a background flush
    }
    expect(api.pending, 0);

    final board = await api.leaderboard('maze', 'week', 'best');
    expect(board.any((e) => e.userId == p.userId && e.value == 120), isTrue);
    final me = await api.myRank('maze', 'all', 'total');
    expect(me.value, 120);
    final upd = await api.updateProfile(avatarId: 's1-c2-i3');
    expect(upd.avatarId, 's1-c2-i3');
  });
}
