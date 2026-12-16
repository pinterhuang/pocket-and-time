/// A minimal HTML5 Canvas 2D context abstraction (pure Dart, no dart:ui).
///
/// The original games draw with the browser 2D API. Porting them against this
/// interface keeps every drawing call 1:1 with the JavaScript source, which
/// makes fidelity verifiable by comparing recorded call streams.
abstract class Ctx2D {
  set fillStyle(String v);
  set strokeStyle(String v);
  set lineWidth(double v);
  set lineCap(String v);
  set font(String v);
  set textAlign(String v);

  void save();
  void restore();
  void translate(double x, double y);
  void scale(double x, double y);
  void rotate(double a);

  void beginPath();
  void closePath();
  void moveTo(double x, double y);
  void lineTo(double x, double y);
  void arc(double x, double y, double r, double a0, double a1, [bool ccw = false]);
  void ellipse(double x, double y, double rx, double ry, double rot, double a0, double a1, [bool ccw = false]);
  void quadraticCurveTo(double cx, double cy, double x, double y);
  void bezierCurveTo(double c1x, double c1y, double c2x, double c2y, double x, double y);
  void roundRect(double x, double y, double w, double h, double r);

  void fill();
  void stroke();
  void fillRect(double x, double y, double w, double h);
  void strokeRect(double x, double y, double w, double h);
  void clearRect(double x, double y, double w, double h);
  void fillText(String text, double x, double y);
}

/// Records every call/property-set as a normalised list, used by tests to
/// compare against the same recording taken from the original JavaScript.
class RecordingCtx implements Ctx2D {
  final List<List<Object?>> log = [];

  static Object? _n(Object? v) {
    if (v is double) {
      final r = double.parse(v.toStringAsFixed(6));
      return r == r.truncateToDouble() ? r.toInt() : r;
    }
    if (v is int) return v;
    return v;
  }

  void _op(String name, List<Object?> args) => log.add([name, ...args.map(_n)]);
  void _set(String name, Object v) => log.add(['set', name, _n(v)]);

  @override
  set fillStyle(String v) => _set('fillStyle', v);
  @override
  set strokeStyle(String v) => _set('strokeStyle', v);
  @override
  set lineWidth(double v) => _set('lineWidth', v);
  @override
  set lineCap(String v) => _set('lineCap', v);
  @override
  set font(String v) => _set('font', v);
  @override
  set textAlign(String v) => _set('textAlign', v);

  @override
  void save() => _op('save', []);
  @override
  void restore() => _op('restore', []);
  @override
  void translate(double x, double y) => _op('translate', [x, y]);
  @override
  void scale(double x, double y) => _op('scale', [x, y]);
  @override
  void rotate(double a) => _op('rotate', [a]);
  @override
  void beginPath() => _op('beginPath', []);
  @override
  void closePath() => _op('closePath', []);
  @override
  void moveTo(double x, double y) => _op('moveTo', [x, y]);
  @override
  void lineTo(double x, double y) => _op('lineTo', [x, y]);
  @override
  void arc(double x, double y, double r, double a0, double a1, [bool ccw = false]) =>
      _op('arc', ccw ? [x, y, r, a0, a1, true] : [x, y, r, a0, a1]);
  @override
  void ellipse(double x, double y, double rx, double ry, double rot, double a0, double a1, [bool ccw = false]) =>
      _op('ellipse', ccw ? [x, y, rx, ry, rot, a0, a1, true] : [x, y, rx, ry, rot, a0, a1]);
  @override
  void quadraticCurveTo(double cx, double cy, double x, double y) => _op('quadraticCurveTo', [cx, cy, x, y]);
  @override
  void bezierCurveTo(double c1x, double c1y, double c2x, double c2y, double x, double y) =>
      _op('bezierCurveTo', [c1x, c1y, c2x, c2y, x, y]);
  @override
  void roundRect(double x, double y, double w, double h, double r) => _op('roundRect', [x, y, w, h, r]);
  @override
  void fill() => _op('fill', []);
  @override
  void stroke() => _op('stroke', []);
  @override
  void fillRect(double x, double y, double w, double h) => _op('fillRect', [x, y, w, h]);
  @override
  void strokeRect(double x, double y, double w, double h) => _op('strokeRect', [x, y, w, h]);
  @override
  void clearRect(double x, double y, double w, double h) => _op('clearRect', [x, y, w, h]);
  @override
  void fillText(String text, double x, double y) => _op('fillText', [text, x, y]);
}
