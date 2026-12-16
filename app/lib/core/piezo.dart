/// Receives tone requests exactly as the original `PiezoSoundEngine.playTone`
/// would have issued them to Web Audio. Concrete outputs: audio synth, test log.
abstract class ToneOutput {
  void tone(double freq, double dur, String type, double vol, double delay);
}

/// Base for per-game sound engines (melodies are defined by each game).
abstract class PiezoEngine {
  PiezoEngine(this.out);
  final ToneOutput out;
  bool muted = false;

  /// Called by games before sound/at start (browser AudioContext resume).
  void init() {}

  /// `notes.forEach((n,i) => playTone(n, dur(i), 'square', vol, i*step))`
  void seq(List<num> notes, double Function(int i) dur, double vol, double step, [String type = 'square']) {
    for (var i = 0; i < notes.length; i++) {
      playTone(notes[i].toDouble(), dur(i), type, vol, i * step);
    }
  }

  void playTone(double freq, [double dur = 0.05, String type = 'square', double vol = 0.08, double delay = 0]) {
    if (muted) return;
    out.tone(freq, dur, type, vol, delay);
  }
}

/// Events the game raises toward the host app.
class HostEvents {
  HostEvents({this.onHaptic, this.onScore, this.onGameOver});
  final void Function(String style)? onHaptic;
  final void Function(Map<String, Object?> payload)? onScore;

  /// New in the Flutter port: fired once when a (non-training) run ends.
  final void Function(int score, int durationMs, String mode)? onGameOver;

  void haptic(String style) => onHaptic?.call(style);
  void score(Map<String, Object?> payload) => onScore?.call(payload);
  void gameOver(int score, int durationMs, String mode) => onGameOver?.call(score, durationMs, mode);
}

/// Source of randomness; injectable so traces are reproducible.
typedef RandomFn = double Function();
