import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/game_core.dart';
import '../core/piezo.dart';
import '../games/registry.dart';
import 'api_client.dart';
import 'app_settings.dart';
import 'game_spec.dart';
import 'tone_synth.dart';

/// Owns one running cartridge: clock, haptics, high-score persistence and input.
class GameSession extends ChangeNotifier {
  GameSession._(this.spec, this.game, this.frame);

  final GameSpec spec;
  final GameCore game;

  /// Bumps every frame; LCD painters listen to this.
  final ValueNotifier<int> frame;
  final Stopwatch _clock = Stopwatch()..start();

  /// Called once per finished run (score, duration, mode). Used for leaderboards later.
  void Function(int score, int durationMs, String mode)? onRunFinished;

  static Future<GameSession> create(GameSpec spec, SoloudToneOutput audio) async {
    final prefs = await SharedPreferences.getInstance();
    final hiKey = 'hi_${spec.key}';
    late GameSession session;
    final rng = math.Random();
    final game = makeGame(
      spec.key,
      audio,
      HostEvents(
        onHaptic: _haptic,
        onScore: (p) => AppSettings.instance.onScore(spec.key, p),
        onGameOver: (s, d, m) {
          ApiClient.instance.submitRun(spec.key, m, s, d);
          session.onRunFinished?.call(s, d, m);
        },
      ),
      rng.nextDouble,
      DateTime.now,
      highScore: prefs.getInt(hiKey) ?? 0,
      onSaveHighScore: (v) => prefs.setInt(hiKey, v),
      onUiChanged: () => session.notifyListeners(),
    );
    session = GameSession._(spec, game, ValueNotifier(0));
    game.input('TIME'); // original boots into the clock/demo mode
    return session;
  }

  static void _haptic(String style) {
    if (!AppSettings.instance.haptics) return;
    switch (style) {
      case 'light':
        HapticFeedback.selectionClick();
      case 'medium':
        HapticFeedback.lightImpact();
      case 'heavy':
      case 'error':
        HapticFeedback.heavyImpact();
      default:
        HapticFeedback.mediumImpact();
    }
  }

  bool get idle => game.mode == Mode.time || game.mode == Mode.gameOver;

  void tick() {
    game.update(_clock.elapsedMicroseconds / 1000.0);
    frame.value++;
  }

  /// On-screen button / pad press. ACTION buttons do nothing while idle
  /// (only the keyboard Space/Z starts a game, like the original).
  void press(String action, {bool fromKeyboard = false}) {
    if (!fromKeyboard && idle && (action == 'ACTION' || action == 'ACTION2')) return;
    game.input(action);
  }

  @override
  void dispose() {
    frame.dispose();
    super.dispose();
  }
}
