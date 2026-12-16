import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/game_spec.dart';
import 'package:pocket_and_time/shell/handheld_page.dart';
import 'package:pocket_and_time/shell/tone_synth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders each cartridge page to PNG for visual comparison with the original HTML.
/// SHELL_OUT=<dir> flutter test test/shell_golden_test.dart
void main() {
  final out = Platform.environment['SHELL_OUT'];
  testWidgets('dump shells', (tester) async {
    if (out == null) return;
    SharedPreferences.setMockInitialValues({});
    for (final f in {'Orbitron': 'assets/fonts/Orbitron.ttf', 'NotoSansTC': 'assets/fonts/NotoSansTC.ttf'}.entries) {
      final loader = FontLoader(f.key)..addFont(Future.value(ByteData.sublistView(File(f.value).readAsBytesSync())));
      await loader.load();
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 760);
    final key = GlobalKey();
    for (final spec in kGames) {
      await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, home: HandheldPage(key: ValueKey(spec.key), spec: spec, audio: SoloudToneOutput()))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async => (await (await b.toImage()).toByteData(format: ui.ImageByteFormat.png))!);
      File('$out/f_${spec.key}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    }
  });
}
