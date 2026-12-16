import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gamepads/gamepads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_spec.dart';

/// Per-game mapping from logical actions to keyboard keys and gamepad inputs.
///
/// A binding is a string: `k:<keyId>` for a keyboard key, `g:<name>` for a gamepad
/// button and `g:<name>:+` / `g:<name>:-` for one direction of an analog axis.
class InputBindings extends ChangeNotifier {
  InputBindings._();
  static final InputBindings instance = InputBindings._();

  static const _prefsKey = 'keymap_v1';
  static const systemActions = ['GAME_A', 'GAME_B', 'TIME'];

  final Map<String, Map<String, List<String>>> _custom = {};
  SharedPreferences? _prefs;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_prefsKey);
    if (raw != null) {
      try {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((g, m) {
          _custom[g] = (m as Map<String, dynamic>).map((a, l) => MapEntry(a, List<String>.from(l as List)));
        });
      } catch (_) {/* corrupt data: fall back to defaults */}
    }
    GamepadHub.instance.start();
  }

  /// Logical actions a cartridge reacts to, in display order.
  static List<String> actionsFor(GameSpec spec) {
    final out = <String>[];
    for (final p in [...spec.leftPad, ...spec.rightPad]) {
      if (!out.contains(p.action)) out.add(p.action);
    }
    // Movement keys that the casing has no button for but the cartridge accepts.
    for (final a in ['LEFT', 'RIGHT', 'UP', 'DOWN']) {
      if (spec.dual && !out.contains(a)) out.add(a);
    }
    if (!out.contains('ACTION')) out.add('ACTION'); // Space/Z also starts a game
    return [...out, ...systemActions];
  }

  static List<String> defaultsFor(GameSpec spec, String action) {
    String k(LogicalKeyboardKey x) => 'k:${x.keyId}';
    switch (action) {
      case 'LEFT': return [k(LogicalKeyboardKey.arrowLeft), k(LogicalKeyboardKey.keyA)];
      case 'RIGHT': return [k(LogicalKeyboardKey.arrowRight), k(LogicalKeyboardKey.keyD)];
      case 'UP': return [k(LogicalKeyboardKey.arrowUp), k(LogicalKeyboardKey.keyW)];
      case 'DOWN': return [k(LogicalKeyboardKey.arrowDown), k(LogicalKeyboardKey.keyS)];
      case 'ACTION':
        return [k(LogicalKeyboardKey.space), k(LogicalKeyboardKey.keyZ), if (spec.key == 'chef') k(LogicalKeyboardKey.arrowUp)];
      case 'ACTION2': return [k(LogicalKeyboardKey.keyX), k(LogicalKeyboardKey.enter)];
      case 'GAME_A': return [k(LogicalKeyboardKey.digit1)];
      case 'GAME_B': return [k(LogicalKeyboardKey.digit2)];
      case 'TIME': return [k(LogicalKeyboardKey.digit3)];
    }
    return const [];
  }

  List<String> bindingsOf(GameSpec spec, String action) => _custom[spec.key]?[action] ?? defaultsFor(spec, action);

  /// Action triggered by [binding] in this cartridge, if any.
  String? lookup(GameSpec spec, String binding) {
    for (final a in actionsFor(spec)) {
      if (bindingsOf(spec, a).contains(binding)) return a;
    }
    return null;
  }

  /// Which action already owns [binding] (to warn about conflicts).
  String? owner(GameSpec spec, String binding, {String? except}) {
    for (final a in actionsFor(spec)) {
      if (a != except && bindingsOf(spec, a).contains(binding)) return a;
    }
    return null;
  }

  void _materialize(GameSpec spec) {
    _custom.putIfAbsent(spec.key, () => {for (final a in actionsFor(spec)) a: List.of(defaultsFor(spec, a))});
  }

  /// Binds [binding] to [action]; steals it from any other action of the same game.
  void add(GameSpec spec, String action, String binding) {
    _materialize(spec);
    final m = _custom[spec.key]!;
    for (final l in m.values) {
      l.remove(binding);
    }
    final l = m.putIfAbsent(action, () => []);
    if (!l.contains(binding)) l.add(binding);
    _save();
  }

  void clear(GameSpec spec, String action) {
    _materialize(spec);
    _custom[spec.key]![action] = [];
    _save();
  }

  void removeOne(GameSpec spec, String action, String binding) {
    _materialize(spec);
    _custom[spec.key]![action]?.remove(binding);
    _save();
  }

  void resetGame(GameSpec spec) {
    _custom.remove(spec.key);
    _save();
  }

  bool isCustom(GameSpec spec) => _custom.containsKey(spec.key);

  void _save() {
    _prefs?.setString(_prefsKey, jsonEncode(_custom));
    notifyListeners();
  }

  static String keyBinding(LogicalKeyboardKey k) => 'k:${k.keyId}';

  /// Human readable label of a binding.
  static String label(String b) {
    if (b.startsWith('k:')) {
      final id = int.tryParse(b.substring(2));
      final k = id == null ? null : LogicalKeyboardKey.findKeyByKeyId(id);
      final n = k?.keyLabel ?? '';
      if (k == LogicalKeyboardKey.space) return 'Space';
      if (k == LogicalKeyboardKey.enter) return 'Enter';
      if (k == LogicalKeyboardKey.arrowLeft) return '←';
      if (k == LogicalKeyboardKey.arrowRight) return '→';
      if (k == LogicalKeyboardKey.arrowUp) return '↑';
      if (k == LogicalKeyboardKey.arrowDown) return '↓';
      return n.isEmpty ? (k?.debugName ?? b) : n.toUpperCase();
    }
    final p = b.substring(2);
    return '🎮 ${p.replaceAll(':+', ' +').replaceAll(':-', ' −')}';
  }
}

/// Turns raw gamepad events into discrete "pressed" bindings (edge-triggered,
/// analog axes get a dead zone with hysteresis).
class GamepadHub {
  GamepadHub._();
  static final GamepadHub instance = GamepadHub._();

  final _out = StreamController<String>.broadcast();
  Stream<String> get presses => _out.stream;
  StreamSubscription<GamepadEvent>? _sub;
  final Set<String> _down = {};

  /// Number of controller events seen; lets the UI show that a pad is alive.
  final ValueNotifier<String?> lastInput = ValueNotifier(null);

  void start() {
    if (_sub != null || kIsWeb) return;
    try {
      _sub = Gamepads.events.listen(_onEvent, onError: (_) {});
    } catch (_) {/* platform without gamepad support */}
  }

  void _onEvent(GamepadEvent e) {
    if (e.type == KeyType.analog) {
      final v = e.value;
      for (final sign in const ['+', '-']) {
        final id = 'g:${e.key}:$sign';
        final active = sign == '+' ? v > 0.6 : v < -0.6;
        final released = sign == '+' ? v < 0.3 : v > -0.3;
        if (active && _down.add(id)) {
          _emit(id);
        } else if (released) {
          _down.remove(id);
        }
      }
    } else {
      final id = 'g:${e.key}';
      if (e.value > 0.5) {
        if (_down.add(id)) _emit(id);
      } else {
        _down.remove(id);
      }
    }
  }

  void _emit(String id) {
    lastInput.value = id;
    _out.add(id);
  }
}
