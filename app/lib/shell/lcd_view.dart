import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/flutter_ctx2d.dart';
import 'game_session.dart';

/// One LCD glass: green gradient + the game's canvas drawing.
class LcdView extends StatelessWidget {
  const LcdView({super.key, required this.session, this.screen = 0, required this.aspect, this.minW = 320, this.minH = 200});
  final GameSession session;
  final int screen;
  final double aspect;
  final double minW, minH;

  @override
  Widget build(BuildContext context) {
    final dpr = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    return AspectRatio(
      aspectRatio: aspect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFFA7B096), Color(0xFF9CA58B), Color(0xFF879176)], stops: [0, 0.55, 1],
          ),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF1A1D17), width: 2),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _LcdPainter(session, screen, dpr, minW, minH),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}

class _LcdPainter extends CustomPainter {
  _LcdPainter(this.session, this.screen, this.dpr, this.minW, this.minH) : super(repaint: session.frame);
  final GameSession session;
  final int screen;
  final double dpr, minW, minH;

  @override
  void paint(Canvas canvas, Size size) {
    // The original sizes its canvas to element size × devicePixelRatio (≤2), min 320×200.
    final w = math.max(minW, (size.width * dpr).floorToDouble());
    final h = math.max(minH, (size.height * dpr).floorToDouble());
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / w, size.height / h);
    session.game.render(FlutterCtx2D(canvas), w, h, screen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LcdPainter old) => true;
}
