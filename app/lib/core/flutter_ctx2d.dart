import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

import 'ctx2d.dart';

/// [Ctx2D] backed by a Flutter [ui.Canvas], following HTML5 canvas semantics.
class FlutterCtx2D implements Ctx2D {
  FlutterCtx2D(this._c, {this.fontFamilyMap = const {'Orbitron': 'Orbitron', 'Noto Sans TC': 'NotoSansTC'}});

  final ui.Canvas _c;

  /// Maps CSS family names (e.g. "Orbitron") to registered Flutter families.
  final Map<String, String> fontFamilyMap;

  ui.Color _fill = const ui.Color(0xFF000000);
  ui.Color _stroke = const ui.Color(0xFF000000);
  double _lineWidth = 1;
  ui.StrokeCap _cap = ui.StrokeCap.butt;
  String _font = '10px sans-serif';
  TextAlign _align = TextAlign.left;
  final List<_Saved> _stack = [];
  ui.Path _path = ui.Path();

  // Canvas semantics: the current path is fixed in device space. When the CTM
  // changes, the stored (user-space) path is re-expressed in the new user space
  // (same as Blink), so e.g. stroke() after restore() draws leftover subpaths
  // where they were originally built.
  Matrix4 _ctm = Matrix4.identity();

  void _setCtm(Matrix4 next) {
    final inv = Matrix4.copy(next);
    if (inv.invert() != 0) {
      final delta = inv.multiplied(_ctm); // inv(next) * old
      _path = _path.transform(delta.storage);
    }
    _ctm = next;
  }

  static final _rgba = RegExp(r'^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$');

  static ui.Color parseColor(String s) {
    s = s.trim();
    if (s.startsWith('#')) {
      var h = s.substring(1);
      if (h.length == 3) h = h.split('').map((e) => '$e$e').join();
      return ui.Color(0xFF000000 | int.parse(h, radix: 16));
    }
    final m = _rgba.firstMatch(s);
    if (m != null) {
      final a = m.group(4) == null ? 1.0 : double.parse(m.group(4)!);
      return ui.Color.fromARGB((a * 255).round().clamp(0, 255), double.parse(m.group(1)!).round(),
          double.parse(m.group(2)!).round(), double.parse(m.group(3)!).round());
    }
    throw FormatException('Unsupported color: $s');
  }

  @override
  set fillStyle(String v) => _fill = parseColor(v);
  @override
  set strokeStyle(String v) => _stroke = parseColor(v);
  @override
  set lineWidth(double v) => _lineWidth = v;
  @override
  set lineCap(String v) => _cap = v == 'round' ? ui.StrokeCap.round : (v == 'square' ? ui.StrokeCap.square : ui.StrokeCap.butt);
  @override
  set font(String v) => _font = v;
  @override
  set textAlign(String v) =>
      _align = v == 'center' ? TextAlign.center : (v == 'right' || v == 'end' ? TextAlign.right : TextAlign.left);

  @override
  void save() {
    _c.save();
    _stack.add(_Saved(_fill, _stroke, _lineWidth, _cap, _font, _align, Matrix4.copy(_ctm)));
  }

  @override
  void restore() {
    if (_stack.isEmpty) return;
    _c.restore();
    final s = _stack.removeLast();
    _fill = s.fill;
    _stroke = s.stroke;
    _lineWidth = s.lineWidth;
    _cap = s.cap;
    _font = s.font;
    _align = s.align;
    _setCtm(s.ctm);
  }

  @override
  void translate(double x, double y) {
    _c.translate(x, y);
    _setCtm(Matrix4.copy(_ctm)..translateByDouble(x, y, 0, 1));
  }
  @override
  void scale(double x, double y) {
    _c.scale(x, y);
    _setCtm(Matrix4.copy(_ctm)..scaleByDouble(x, y, 1, 1));
  }
  @override
  void rotate(double a) {
    _c.rotate(a);
    _setCtm(Matrix4.copy(_ctm)..rotateZ(a));
  }

  @override
  void beginPath() => _path = ui.Path();
  @override
  void closePath() => _path.close();
  @override
  void moveTo(double x, double y) => _path.moveTo(x, y);
  @override
  void lineTo(double x, double y) {
    // Canvas: lineTo on an empty path behaves like moveTo.
    _path.lineTo(x, y);
  }

  static const _tau = 2 * math.pi;

  /// Appends canvas-style arc segments (angles are parametric, y-down).
  void _arcInto(ui.Path p, ui.Rect rect, double a0, double a1, bool ccw) {
    double sweep;
    if (!ccw) {
      sweep = a1 - a0;
      if (sweep >= _tau) {
        sweep = _tau;
      } else if (sweep < 0) {
        sweep = sweep % _tau;
      }
    } else {
      sweep = a1 - a0;
      if (sweep <= -_tau) {
        sweep = -_tau;
      } else if (sweep > 0) {
        sweep = sweep % _tau - _tau;
      }
    }
    if (sweep.abs() >= _tau) {
      final h = sweep.sign * math.pi;
      p.arcTo(rect, a0, h, false);
      p.arcTo(rect, a0 + h, h, false);
    } else {
      p.arcTo(rect, a0, sweep, false);
    }
  }

  @override
  void arc(double x, double y, double r, double a0, double a1, [bool ccw = false]) {
    _arcInto(_path, ui.Rect.fromCircle(center: ui.Offset(x, y), radius: r), a0, a1, ccw);
  }

  @override
  void ellipse(double x, double y, double rx, double ry, double rot, double a0, double a1, [bool ccw = false]) {
    final sub = ui.Path();
    _arcInto(sub, ui.Rect.fromLTRB(-rx, -ry, rx, ry), a0, a1, ccw);
    final cr = math.cos(rot), sr = math.sin(rot);
    final m = Float64List.fromList([cr, sr, 0, 0, -sr, cr, 0, 0, 0, 0, 1, 0, x, y, 0, 1]);
    _path.extendWithPath(sub.transform(m), ui.Offset.zero);
  }

  @override
  void quadraticCurveTo(double cx, double cy, double x, double y) => _path.quadraticBezierTo(cx, cy, x, y);
  @override
  void bezierCurveTo(double c1x, double c1y, double c2x, double c2y, double x, double y) =>
      _path.cubicTo(c1x, c1y, c2x, c2y, x, y);

  @override
  void roundRect(double x, double y, double w, double h, double r) {
    _path.addRRect(ui.RRect.fromRectXY(ui.Rect.fromLTWH(x, y, w, h), r, r));
  }

  ui.Paint get _fillPaint => ui.Paint()
    ..style = ui.PaintingStyle.fill
    ..color = _fill
    ..isAntiAlias = true;

  ui.Paint get _strokePaint => ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..color = _stroke
    ..strokeWidth = _lineWidth
    ..strokeCap = _cap
    ..strokeJoin = ui.StrokeJoin.miter
    ..strokeMiterLimit = 10
    ..isAntiAlias = true;

  @override
  void fill() => _c.drawPath(_path, _fillPaint);
  @override
  void stroke() => _c.drawPath(_path, _strokePaint);
  @override
  void fillRect(double x, double y, double w, double h) => _c.drawRect(ui.Rect.fromLTWH(x, y, w, h), _fillPaint);
  @override
  void strokeRect(double x, double y, double w, double h) => _c.drawRect(ui.Rect.fromLTWH(x, y, w, h), _strokePaint);

  /// The painter starts every frame on a fresh surface, so a full-canvas clear
  /// is a no-op; partial clears are not used by the games.
  @override
  void clearRect(double x, double y, double w, double h) {}

  static final _fontRe = RegExp(r'^(?:(\d{3}|bold|normal)\s+)?([\d.]+)px\s+(.+)$');

  @override
  void fillText(String text, double x, double y) {
    final m = _fontRe.firstMatch(_font);
    var weight = FontWeight.w400;
    var size = 10.0;
    String? family;
    if (m != null) {
      final w = m.group(1);
      if (w == 'bold') {
        weight = FontWeight.w700;
      } else if (w != null && w != 'normal') {
        weight = FontWeight.values[(int.parse(w) ~/ 100 - 1).clamp(0, 8)];
      }
      size = double.parse(m.group(2)!);
      final first = m.group(3)!.split(',').first.trim().replaceAll('"', '').replaceAll("'", '');
      family = fontFamilyMap[first];
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: _fill, fontSize: size, fontWeight: weight, fontFamily: family, fontVariations: [ui.FontVariation('wght', weight.value.toDouble())], height: null)),
      textDirection: TextDirection.ltr,
    )..layout();
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    var dx = x;
    if (_align == TextAlign.center) dx = x - tp.width / 2;
    if (_align == TextAlign.right) dx = x - tp.width;
    tp.paint(_c, ui.Offset(dx, y - base));
    tp.dispose();
  }
}

class _Saved {
  _Saved(this.fill, this.stroke, this.lineWidth, this.cap, this.font, this.align, this.ctm);
  final Matrix4 ctm;
  final ui.Color fill, stroke;
  final double lineWidth;
  final ui.StrokeCap cap;
  final String font;
  final TextAlign align;
}

/// Replays a recorded op log (from [RecordingCtx] or the JS oracle) onto [ctx].
void replayOps(Ctx2D ctx, List<dynamic> ops) {
  for (final op in ops) {
    final a = op as List;
    final n = a[0] as String;
    double d(int i) => (a[i] as num).toDouble();
    switch (n) {
      case 'set':
        final v = a[2];
        switch (a[1]) {
          case 'fillStyle':
            ctx.fillStyle = v as String;
          case 'strokeStyle':
            ctx.strokeStyle = v as String;
          case 'lineWidth':
            ctx.lineWidth = (v as num).toDouble();
          case 'lineCap':
            ctx.lineCap = v as String;
          case 'font':
            ctx.font = v as String;
          case 'textAlign':
            ctx.textAlign = v as String;
        }
      case 'save':
        ctx.save();
      case 'restore':
        ctx.restore();
      case 'translate':
        ctx.translate(d(1), d(2));
      case 'scale':
        ctx.scale(d(1), d(2));
      case 'rotate':
        ctx.rotate(d(1));
      case 'beginPath':
        ctx.beginPath();
      case 'closePath':
        ctx.closePath();
      case 'moveTo':
        ctx.moveTo(d(1), d(2));
      case 'lineTo':
        ctx.lineTo(d(1), d(2));
      case 'arc':
        ctx.arc(d(1), d(2), d(3), d(4), d(5), a.length > 6 && a[6] == true);
      case 'ellipse':
        ctx.ellipse(d(1), d(2), d(3), d(4), d(5), d(6), d(7), a.length > 8 && a[8] == true);
      case 'quadraticCurveTo':
        ctx.quadraticCurveTo(d(1), d(2), d(3), d(4));
      case 'bezierCurveTo':
        ctx.bezierCurveTo(d(1), d(2), d(3), d(4), d(5), d(6));
      case 'roundRect':
        ctx.roundRect(d(1), d(2), d(3), d(4), d(5));
      case 'fill':
        ctx.fill();
      case 'stroke':
        ctx.stroke();
      case 'fillRect':
        ctx.fillRect(d(1), d(2), d(3), d(4));
      case 'strokeRect':
        ctx.strokeRect(d(1), d(2), d(3), d(4));
      case 'clearRect':
        ctx.clearRect(d(1), d(2), d(3), d(4));
      case 'fillText':
        ctx.fillText(a[1] as String, d(2), d(3));
    }
  }
}
