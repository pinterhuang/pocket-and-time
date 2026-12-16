import 'ctx2d.dart';

/// Ink colours of one cartridge's LCD (each game tweaks them slightly).
class LcdPalette {
  const LcdPalette(this.shadow, this.ink, this.ghost);
  final String shadow, ink, ghost;
}

const catPalette = LcdPalette('rgba(20,26,17,0.24)', '#191f16', 'rgba(25,31,22,0.085)');

/// Shared LCD drawing helpers (1:1 with the originals in the *-gw.html files).
void drawSegment(Ctx2D ctx, bool act, void Function(Ctx2D) fn, [LcdPalette pal = catPalette]) {
  ctx.save();
  if (act) {
    ctx.save();
    ctx.translate(2, 2.5);
    ctx.fillStyle = pal.shadow;
    ctx.strokeStyle = pal.shadow;
    fn(ctx);
    ctx.restore();
    ctx.fillStyle = pal.ink;
    ctx.strokeStyle = pal.ink;
  } else {
    ctx.fillStyle = pal.ghost;
    ctx.strokeStyle = pal.ghost;
  }
  fn(ctx);
  ctx.restore();
}

const _sevenSegMap = <String, List<int>>{
  '0': [1, 1, 1, 1, 1, 1, 0],
  '1': [0, 1, 1, 0, 0, 0, 0],
  '2': [1, 1, 0, 1, 1, 0, 1],
  '3': [1, 1, 1, 1, 0, 0, 1],
  '4': [0, 1, 1, 0, 0, 1, 1],
  '5': [1, 0, 1, 1, 0, 1, 1],
  '6': [1, 0, 1, 1, 1, 1, 1],
  '7': [1, 1, 1, 0, 0, 0, 0],
  '8': [1, 1, 1, 1, 1, 1, 1],
  '9': [1, 1, 1, 1, 0, 1, 1],
  ' ': [0, 0, 0, 0, 0, 0, 0],
};

void drawSevenSegmentDigit(Ctx2D ctx, double x, double y, double w, double h, String ch,
    [LcdPalette pal = catPalette, double minThickness = 2.2]) {
  final segs = _sevenSegMap[ch] ?? _sevenSegMap[' ']!;
  final t = w * 0.18 > minThickness ? w * 0.18 : minThickness;
  final hh = h / 2;
  final coords = <List<double>>[
    [x + t, y, w - 2 * t, t],
    [x + w - t, y + t, t, hh - 1.5 * t],
    [x + w - t, y + hh + 0.5 * t, t, hh - 1.5 * t],
    [x + t, y + h - t, w - 2 * t, t],
    [x, y + hh + 0.5 * t, t, hh - 1.5 * t],
    [x, y + t, t, hh - 1.5 * t],
    [x + t, y + hh - t / 2, w - 2 * t, t],
  ];
  for (var i = 0; i < coords.length; i++) {
    final r = coords[i];
    drawSegment(ctx, segs[i] == 1, (c) {
      c.beginPath();
      c.roundRect(r[0], r[1], r[2], r[3], t * 0.4);
      c.fill();
    }, pal);
  }
}
