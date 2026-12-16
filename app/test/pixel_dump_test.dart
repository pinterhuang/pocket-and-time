import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/core/flutter_ctx2d.dart';

/// Renders recorded op streams with FlutterCtx2D to PNG (for pixel diff vs Chrome).
/// PIXEL_DIR=<dir containing cases.json> flutter test test/pixel_dump_test.dart
void main() {
  final dir = Platform.environment['PIXEL_DIR'];
  test('dump pixel cases', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // flutter test does not register pubspec fonts for dart:ui text: load them explicitly.
    for (final f in {'Orbitron': 'assets/fonts/Orbitron.ttf', 'NotoSansTC': 'assets/fonts/NotoSansTC.ttf'}.entries) {
      final loader = FontLoader(f.key)..addFont(Future.value(ByteData.sublistView(File(f.value).readAsBytesSync())));
      await loader.load();
    }
    final cases = jsonDecode(File('$dir/cases.json').readAsStringSync()) as List;
    for (final c in cases) {
      final w = c['w'] as int, h = c['h'] as int;
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      replayOps(FlutterCtx2D(canvas), c['ops'] as List);
      final img = await rec.endRecording().toImage(w, h);
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/flutter${c['id']}.png').writeAsBytesSync(bytes.buffer.asUint8List());
    }
  });
}
