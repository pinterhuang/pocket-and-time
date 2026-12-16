import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/tone_synth.dart';

/// Compares SoloudToneOutput.renderWav with Chrome OfflineAudioContext renders of the original synth.
/// AUDIO_REF=<ref.json> flutter test test/audio_compare_test.dart
void main() {
  final ref = Platform.environment['AUDIO_REF'];
  test('tone synth matches Web Audio', () {
    if (ref == null) return;
    final cases = jsonDecode(File(ref).readAsStringSync()) as List;
    for (final c in cases) {
      final t = (c['tone'] as List);
      final want = [for (final v in c['data'] as List) (v as num).toDouble()];
      final wav = SoloudToneOutput.renderWav((t[0] as num).toDouble(), (t[1] as num).toDouble(), t[2] as String, (t[3] as num).toDouble(), (t[4] as num).toDouble());
      final bd = ByteData.sublistView(wav);
      final n = (wav.length - 44) ~/ 2;
      final got = [for (var i = 0; i < n; i++) bd.getInt16(44 + i * 2, Endian.little) / 32767];
      final len = math.min(n, want.length);
      var err = 0.0, ref2 = 0.0, peakW = 0.0, peakG = 0.0;
      for (var i = 0; i < len; i++) {
        final d = got[i] - want[i];
        err += d * d;
        ref2 += want[i] * want[i];
        peakW = math.max(peakW, want[i].abs());
        peakG = math.max(peakG, got[i].abs());
      }
      final rel = math.sqrt(err / math.max(ref2, 1e-12));
      // 5 ms window RMS envelope comparison (phase independent).
      const win = 220;
      var worst = 0.0, sumLog = 0.0, cnt = 0;
      double rms(List<double> a, int s0) {
        var e = 0.0;
        for (var i = s0; i < s0 + win && i < len; i++) {
          e += a[i] * a[i];
        }
        return math.sqrt(e / win);
      }
      var peakEnv = 0.0;
      for (var s0 = 0; s0 < len; s0 += win) {
        peakEnv = math.max(peakEnv, rms(want, s0));
      }
      for (var s0 = 0; s0 < len - win; s0 += win) {
        final w = rms(want, s0), g = rms(got, s0);
        if (w < peakEnv * 0.05) continue;
        final r = g / w;
        worst = math.max(worst, (r - 1).abs());
        sumLog += math.log(r);
        cnt++;
      }
      // ignore: avoid_print
      print('   envelope windows=$cnt worst|ratio-1|=${(worst * 100).toStringAsFixed(1)}% mean gain=${(math.exp(sumLog / math.max(cnt, 1))).toStringAsFixed(3)}');
      // ignore: avoid_print
      print('$t  samples got=$n want=${want.length}  relRMSerr=${(rel * 100).toStringAsFixed(2)}%  peak got=${peakG.toStringAsFixed(3)} want=${peakW.toStringAsFixed(3)}');
    }
  });
}
