import 'ctx2d.dart';

/// Game modes shared by all cartridges (names match the JS `MODES` values).
class Mode {
  static const time = 'TIME';
  static const gameA = 'GAME_A';
  static const gameB = 'GAME_B';
  static const training = 'TRAINING';
  static const gameOver = 'GAME_OVER';
}

/// Common surface every ported game exposes to the app shell and test tools.
abstract class GameCore {
  String get mode;
  int get score;
  int get highScore;

  /// Advance the simulation and timers; [now] in ms (monotonic).
  void update(double now);

  /// Number of LCD canvases (2 for the dual-screen cartridge).
  int get screens => 1;

  /// Draw one frame of [screen] in the original canvas pixel space ([w]×[h]).
  void render(Ctx2D ctx, double w, double h, [int screen = 0]);

  /// Logical action (see plan §9): LEFT RIGHT UP DOWN ACTION ACTION2 START GAME_A GAME_B TIME ACL SOUND TRAINING.
  void input(String action);

  /// Full comparable state (used by the trace tools).
  List<Object?> snapshot();

  /// Whether sound is muted (SOUND button).
  bool get muted;
}

/// Emulates `setTimeout` against the game clock (deterministic, testable).
class Timeouts {
  final List<_Timeout> _items = [];
  int _seq = 0;

  void set(double nowMs, double delayMs, void Function() fn) => _items.add(_Timeout(nowMs + delayMs, _seq++, fn));

  /// Runs every timeout due at [nowMs], earliest first (ties by creation order).
  void fire(double nowMs) {
    while (true) {
      _Timeout? next;
      for (final t in _items) {
        if (t.due <= nowMs && (next == null || t.due < next.due || (t.due == next.due && t.seq < next.seq))) next = t;
      }
      if (next == null) return;
      _items.remove(next);
      next.fn();
    }
  }

  void clear() => _items.clear();
}

class _Timeout {
  _Timeout(this.due, this.seq, this.fn);
  final double due;
  final int seq;
  final void Function() fn;
}
