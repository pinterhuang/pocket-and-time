import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'game_spec.dart';

const _bgColors = [
  Color(0xFFC92A2A), Color(0xFF1C7ED6), Color(0xFF2F9E44), Color(0xFFF08C00),
  Color(0xFF7048E8), Color(0xFF0C8599), Color(0xFFD6336C), Color(0xFF495057),
];

/// Random built-in avatar id like `s3-c5-i2` (shape × colour × game icon), same format the server accepts.
String randomAvatarId([math.Random? r]) {
  r ??= math.Random();
  return 's${r.nextInt(6)}-c${r.nextInt(8)}-i${r.nextInt(8)}';
}

/// Draws an avatar from its id; no images are stored or uploaded.
class AvatarView extends StatelessWidget {
  const AvatarView(this.avatarId, {super.key, this.size = 40});
  final String avatarId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final m = RegExp(r'^s(\d)-c(\d)-i(\d)$').firstMatch(avatarId);
    final s = m == null ? 0 : int.parse(m[1]!), c = m == null ? 7 : int.parse(m[2]!), i = m == null ? 0 : int.parse(m[3]!);
    final color = _bgColors[c % _bgColors.length];
    return SizedBox(
      width: size, height: size,
      child: CustomPaint(
        painter: _ShapePainter(s, color),
        child: Center(child: Icon(kGames[i % kGames.length].icon, size: size * 0.52, color: Colors.white)),
      ),
    );
  }
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.shape, this.color);
  final int shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final fill = Paint()..color = color;
    final ring = Paint()..color = Colors.white24..style = PaintingStyle.stroke..strokeWidth = size.width * 0.06;
    late Path p;
    switch (shape) {
      case 0:
        p = Path()..addOval(r);
      case 1:
        p = Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(size.width * 0.22)));
      case 2:
        p = _poly(size, 6, math.pi / 2);
      case 3:
        p = _poly(size, 4, math.pi / 4 * 0); // diamond
      case 4:
        p = _poly(size, 8, math.pi / 8);
      default:
        p = Path()..addRRect(RRect.fromRectAndCorners(r, topLeft: Radius.circular(size.width * 0.5), topRight: Radius.circular(size.width * 0.5), bottomLeft: Radius.circular(size.width * 0.15), bottomRight: Radius.circular(size.width * 0.15)));
    }
    canvas.drawPath(p, fill);
    canvas.drawPath(p, ring);
  }

  Path _poly(Size s, int n, double rot) {
    final c = s.center(Offset.zero), rad = s.width / 2 * 0.98;
    final p = Path();
    for (var k = 0; k < n; k++) {
      final a = rot + 2 * math.pi * k / n;
      final pt = Offset(c.dx + rad * math.cos(a), c.dy + rad * math.sin(a));
      k == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(covariant _ShapePainter old) => old.shape != shape || old.color != color;
}
