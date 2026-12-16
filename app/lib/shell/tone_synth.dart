import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../core/piezo.dart';

/// Plays piezo tones exactly like the original Web Audio code:
/// oscillator + gain envelope (0.001 → vol in 4 ms, then exponential to 0.0001 at `dur`).
/// Each distinct tone is rendered once to PCM (delay becomes leading silence) and cached.
class SoloudToneOutput implements ToneOutput {
  static const int _rate = 44100;
  final Map<String, AudioSource> _cache = {};
  final Set<String> _loading = {};
  bool _ready = false;
  int _seq = 0;

  Future<void> init() async {
    try {
      await SoLoud.instance.init();
      _ready = true;
    } catch (_) {
      _ready = false; // no audio device: stay silent
    }
  }

  @override
  void tone(double freq, double dur, String type, double vol, double delay) {
    if (!_ready) return;
    final key = '$freq|$dur|$type|$vol|$delay';
    final src = _cache[key];
    if (src != null) {
      SoLoud.instance.play(src);
      return;
    }
    if (!_loading.add(key)) return;
    _load(key, freq, dur, type, vol, delay);
  }

  Future<void> _load(String key, double freq, double dur, String type, double vol, double delay) async {
    try {
      final wav = renderWav(freq, dur, type, vol, delay);
      final src = await SoLoud.instance.loadMem('tone${_seq++}.wav', wav);
      _cache[key] = src;
      SoLoud.instance.play(src);
    } catch (_) {}
    _loading.remove(key);
  }

  /// Renders one tone to a 16-bit mono WAV.
  static Uint8List renderWav(double freq, double dur, String type, double vol, double delay) {
    final lead = (delay * _rate).round();
    final body = (dur * _rate).round();
    final n = lead + body + (0.01 * _rate).round();
    final pcm = Int16List(n);
    // Band-limited additive oscillator (Web Audio oscillators are band-limited too).
    // Web Audio normalises the periodic wave so its Gibbs overshoot peaks at 1.0: square/saw sums peak at ~1.179.
    const gibbs = 1 / 1.1790;
    final harmonics = math.max(1, (_rate / 2 / freq).floor());
    double raw(double x) {
      var acc = 0.0;
      switch (type) {
        case 'sawtooth':
          for (var k = 1; k <= harmonics; k++) {
            acc += (k.isOdd ? 1 : -1) * math.sin(k * x) / k;
          }
          return acc * 2 / math.pi * gibbs;
        case 'triangle':
          for (var k = 1; k <= harmonics; k += 2) {
            acc += (((k - 1) ~/ 2).isEven ? 1 : -1) * math.sin(k * x) / (k * k);
          }
          return acc * 8 / (math.pi * math.pi);
        case 'sine':
          return math.sin(x);
        default: // square
          for (var k = 1; k <= harmonics; k += 2) {
            acc += math.sin(k * x) / k;
          }
          return acc * 4 / math.pi * gibbs;
      }
    }

    // One band-limited period in a table (cheap per-sample lookup, keeps first-play latency low).
    const tableSize = 2048;
    final table = Float64List(tableSize + 1);
    for (var i = 0; i <= tableSize; i++) {
      table[i] = raw(2 * math.pi * i / tableSize);
    }
    double wave(double t) {
      final ph = freq * t;
      final pos = (ph - ph.floorToDouble()) * tableSize;
      final i0 = pos.floor();
      final fr = pos - i0;
      return table[i0] * (1 - fr) + table[i0 + 1] * fr;
    }

    for (var i = 0; i < body; i++) {
      final t = i / _rate;
      double g;
      if (t < 0.004) {
        g = 0.001 + (vol - 0.001) * (t / 0.004);
      } else {
        g = vol * math.pow(0.0001 / vol, (t - 0.004) / math.max(1e-6, dur - 0.004)).toDouble();
      }
      final s = wave(t) * g;
      pcm[lead + i] = (s.clamp(-1.0, 1.0) * 32767).round();
    }
    final data = pcm.buffer.asUint8List();
    final h = ByteData(44);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        h.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + data.length, Endian.little);
    str(8, 'WAVEfmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, _rate, Endian.little);
    h.setUint32(28, _rate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, data.length, Endian.little);
    return Uint8List.fromList([...h.buffer.asUint8List(), ...data]);
  }
}
