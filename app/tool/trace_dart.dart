// Replays a scenario recorded from the original JS game against the Dart port
// and writes a trace in the same format as tool/js_trace.js.
//
//   dart run tool/trace_dart.dart cat scenario.json out.json
import 'dart:convert';
import 'dart:io';

import '../lib/core/ctx2d.dart';
import '../lib/core/piezo.dart';
import '../lib/core/game_core.dart';
import 'registry.dart';

const frameMs = 1000 / 60;
const seed = 12345;

RandomFn lcg(int seed) {
  var s = seed & 0xFFFFFFFF;
  return () {
    s = (s * 1664525 + 1013904223) & 0xFFFFFFFF;
    return s / 4294967296;
  };
}

Object? n(Object? v) {
  if (v is double) {
    final r = double.parse(v.toStringAsFixed(6));
    return r == r.truncateToDouble() ? r.toInt() : r;
  }
  return v;
}

class LogTones implements ToneOutput {
  LogTones(this.log, this.frame);
  final List<Object?> log;
  final int Function() frame;
  @override
  void tone(double f, double d, String t, double v, double dl) => log.add(['tone', frame(), n(f), n(d), t, n(v), n(dl)]);
}

void main(List<String> args) {
  final game = args[0];
  final scenario = jsonDecode(File(args[1]).readAsStringSync()) as Map<String, dynamic>;
  final frames = scenario['frames'] as int;
  final renderEvery = scenario['renderEvery'] as int;
  final byFrame = <int, List<String>>{};
  for (final e in scenario['events'] as List) {
    byFrame.putIfAbsent(e[0] as int, () => []).add(e[1] as String);
  }

  final log = <Object?>[];
  var frame = 0;
  final g = makeGame(
    game,
    LogTones(log, () => frame),
    HostEvents(
      onHaptic: (s) => log.add(['host', frame, 'HAPTIC', s]),
      onScore: (p) => log.add(['host', frame, 'SCORE', p]),
    ),
    lcg(seed),
    () => DateTime(2026, 1, 1, 12, 34, 56),
  );

  final snaps = <Object?>[];
  final renders = <Object?>[];
  const sizes = [
    [800.0, 525.0],
    [1200.0, 787.0]
  ];
  for (var f = 0; f < frames; f++) {
    frame = f;
    for (final a in byFrame[f] ?? const <String>[]) {
      g.input(a);
    }
    g.update(f * frameMs);
    snaps.add([f, ...g.snapshot()]);
    if (f % renderEvery == 0 || (g.mode == Mode.gameOver && f % 7 == 0)) {
      final s = sizes[(f ~/ renderEvery) % sizes.length];
      final ops = <List<Object?>>[];
      for (var k = 0; k < g.screens; k++) {
        if (k > 0) ops.add(['--screen--']);
        final ctx = RecordingCtx();
        g.render(ctx, s[0], s[1], k);
        ops.addAll(ctx.log);
      }
      renders.add([f, s[0].toInt(), s[1].toInt(), ops]);
    }
  }
  File(args[2]).writeAsStringSync(jsonEncode({'snaps': snaps, 'log': log, 'renders': renders}));
  stdout.writeln('trace: ${snaps.length} frames, ${log.length} log entries, ${renders.length} renders');
}
