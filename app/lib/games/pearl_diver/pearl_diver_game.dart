// Dart port of pearl-diver-gw.html (PearlDiverGame): two LCD screens.
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const diverPalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.085)');

class Slot {
  const Slot(this.screen, this.nx, this.ny,
      {this.up, this.down, this.left, this.right, this.isBoat = false, this.tentacleZone, this.isClamSpot = false});
  final String screen;
  final double nx, ny;
  final String? up, down, left, right;
  final bool isBoat, isClamSpot;
  final List<int>? tentacleZone;

  String? link(String dir) => switch (dir) { 'up' => up, 'down' => down, 'left' => left, 'right' => right, _ => null };
}

// Insertion order matters (JS Object.entries order drives draw order).
const diverSlots = <String, Slot>{
  'T0_0': Slot('TOP', 0.22, 0.44, down: 'T1_0', right: 'T0_1', isBoat: true),
  'T0_1': Slot('TOP', 0.46, 0.46, down: 'T1_1', left: 'T0_0', right: 'T0_2'),
  'T0_2': Slot('TOP', 0.72, 0.46, down: 'T1_2', left: 'T0_1'),
  'T1_0': Slot('TOP', 0.24, 0.78, up: 'T0_0', down: 'B0_0', right: 'T1_1'),
  'T1_1': Slot('TOP', 0.48, 0.78, up: 'T0_1', down: 'B0_1', left: 'T1_0', right: 'T1_2'),
  'T1_2': Slot('TOP', 0.72, 0.78, up: 'T0_2', down: 'B0_2', left: 'T1_1'),
  'B0_0': Slot('BOTTOM', 0.34, 0.34, up: 'T1_0', down: 'B1_0', right: 'B0_1', tentacleZone: [0, 2]),
  'B0_1': Slot('BOTTOM', 0.56, 0.34, up: 'T1_1', down: 'B1_1', left: 'B0_0', right: 'B0_2', tentacleZone: [1, 3]),
  'B0_2': Slot('BOTTOM', 0.78, 0.34, up: 'T1_2', down: 'B1_2', left: 'B0_1'),
  'B1_0': Slot('BOTTOM', 0.36, 0.72, up: 'B0_0', right: 'B1_1', tentacleZone: [2, 2]),
  'B1_1': Slot('BOTTOM', 0.58, 0.72, up: 'B0_1', left: 'B1_0', right: 'B1_2', tentacleZone: [1, 2]),
  'B1_2': Slot('BOTTOM', 0.77, 0.70, up: 'B0_2', left: 'B1_1', isClamSpot: true),
};

const _demoRoute = ['T0_0', 'T1_0', 'B0_0', 'B0_1', 'B0_2', 'B1_2', 'B0_2', 'T1_2', 'T0_1'];

class Tentacle {
  Tentacle(this.len, this.dir);
  int len, dir;
}

class DiverSound extends PiezoEngine {
  DiverSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 440 : 370, 0.032, 'square', 0.045);
  void playSwim() => playTone(980, 0.03, 'square', 0.055);
  void playGrabPearl(int cnt) {
    final b = 1175.0 + cnt * 120;
    playTone(b, 0.045, 'square', 0.09, 0);
    playTone(b * 1.33, 0.06, 'square', 0.09, 0.045);
  }

  void playDeposit() => seq([1046, 1318, 1568, 2093], (_) => 0.055, 0.09, 0.05);
  void playLowOxygen() {
    playTone(1760, 0.03, 'square', 0.06, 0);
    playTone(1760, 0.03, 'square', 0.06, 0.06);
  }

  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(300, 0.12, 'sawtooth', 0.11, 0);
    playTone(190, 0.25, 'sawtooth', 0.12, 0.13);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class PearlDiverGame implements GameCore {
  PearlDiverGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
  });

  final DiverSound sound;
  final HostEvents host;
  final RandomFn random;
  final DateTime Function() clock;
  final void Function(int)? onSaveHighScore;
  final void Function()? onUiChanged;
  final Timeouts timeouts = Timeouts();

  @override
  String mode = Mode.time;
  String lastPlayMode = Mode.gameA;
  @override
  int score = 0;
  @override
  int highScore;
  int level = 1;
  bool newRecordBrokenThisRun = false;
  int misses = 0;
  String diverSlotId = 'T0_0';
  int diverFacing = 1;
  double grabTimer = 0;
  int bagPearls = 0, oxygen = 6, oxygenDrainCounter = 0;
  String clamState = 'OPEN_PEARL';
  int clamCycleTick = 0;
  List<Tentacle> tentacles = [Tentacle(1, 1), Tentacle(2, -1), Tentacle(0, 1)];
  double depositFlashTimer = 0, captureFlashTimer = 0, bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0;
  double maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0, demoStep = 0;
  double? _lastFrameTime;
  double demoTimer = 0, _runStartMs = 0, _now = 0;

  void _ui() => onUiChanged?.call();

  @override
  int get screens => 2;

  @override
  bool get muted => sound.muted;

  void startGame(String m) {
    sound.init();
    mode = m;
    if (m != Mode.training) lastPlayMode = m;
    score = 0;
    level = 1;
    newRecordBrokenThisRun = false;
    misses = 0;
    diverSlotId = 'T0_0';
    bagPearls = 0;
    oxygen = 6;
    oxygenDrainCounter = 0;
    clamState = 'OPEN_PEARL';
    clamCycleTick = 0;
    tentacles = [Tentacle(1, 1), Tentacle(2, -1), Tentacle(0, 1)];
    tickAccumulator = 0;
    tickCount = 0;
    _runStartMs = _now;
    _ui();
    sound.playStart();
    host.haptic('medium');
  }

  void enterTimeMode() {
    sound.init();
    mode = Mode.time;
    misses = 0;
    diverSlotId = 'B0_1';
    bagPearls = 2;
    oxygen = 4;
    clamState = 'OPEN_PEARL';
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    bagPearls = 0;
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  bool get _active => mode == Mode.gameA || mode == Mode.gameB || mode == Mode.training;

  void moveDiver(String dir) {
    if (!_active || captureFlashTimer > 0) return;
    final cur = diverSlots[diverSlotId];
    final tgt = cur?.link(dir);
    if (tgt == null) return;
    host.haptic('light');
    if (dir == 'left') diverFacing = -1;
    if (dir == 'right') diverFacing = 1;
    diverSlotId = tgt;
    sound.playSwim();
    final ns = diverSlots[diverSlotId]!;
    if (ns.isBoat) {
      oxygen = 6;
      oxygenDrainCounter = 0;
      if (bagPearls > 0) {
        final wasFull = bagPearls == 5;
        final g = bagPearls * 30 + (wasFull ? 50 : 0);
        bagPearls = 0;
        depositFlashTimer = 600;
        host.haptic('success');
        addScore(g, {'full_bag': wasFull});
        sound.playDeposit();
      }
      return;
    }
    checkHazardCollision();
  }

  void triggerGrabPearl() {
    if (!_active || captureFlashTimer > 0) return;
    grabTimer = 240;
    final s = diverSlots[diverSlotId];
    if (s != null && s.isClamSpot) {
      if (clamState == 'CLOSED') {
        handleMiss();
        return;
      }
      if ((clamState == 'OPEN_PEARL' || clamState == 'WARNING') && bagPearls < 5) {
        bagPearls++;
        clamState = 'OPEN_EMPTY';
        clamCycleTick = 0;
        host.haptic('medium');
        addScore(10);
        sound.playGrabPearl(bagPearls);
        return;
      }
    }
    sound.playSwim();
  }

  void addScore(int pts, [Map<String, Object?> flags = const {}]) {
    final clearStep = score >= 1000 ? 500 : 300;
    final prev = score;
    final pH = prev ~/ clearStep;
    final pLv = math.min(9, 1 + prev ~/ 150);
    score = math.min(9999, score + pts);
    final nH = score ~/ clearStep;
    final nLv = math.min(9, 1 + score ~/ 150);
    level = nLv;
    host.score({'score': score, ...flags});
    if (score == 9999 && prev < 9999) {
      maxFinaleTimer = 2600;
      sound.playMaxFinale();
    }
    if (score > highScore) {
      final had = highScore > 0;
      highScore = score;
      onSaveHighScore?.call(highScore);
      if (had && !newRecordBrokenThisRun) {
        newRecordBrokenThisRun = true;
        newRecordFlashTimer = 1400;
        sound.playNewRecord();
      }
    }
    if (nLv > pLv) {
      levelUpFlashTimer = 1100;
      if (newRecordFlashTimer <= 0 && maxFinaleTimer <= 0) sound.playLevelUp();
    }
    if (nH > pH && misses > 0) {
      misses = 0;
      bonusFlashTimer = 1000;
      sound.playBonus();
    }
  }

  void advanceGameTick() {
    if (captureFlashTimer > 0) return;
    tickCount++;
    sound.playTick(tickCount);
    for (var idx = 0; idx < tentacles.length; idx++) {
      final t = tentacles[idx];
      if ((tickCount + idx) % 2 == 0 || mode == Mode.gameB) {
        t.len += t.dir;
        if (t.len >= 3) {
          t.len = 3;
          t.dir = -1;
        } else if (t.len <= 0) {
          t.len = 0;
          t.dir = 1;
        }
      }
    }
    if (tentacles[0].len >= 2 && tentacles[1].len >= 2 && tentacles[2].len >= 2) {
      tentacles[1].len = 1;
      tentacles[1].dir = -1;
    }
    clamCycleTick++;
    if (clamState == 'OPEN_PEARL' && clamCycleTick >= 5) {
      clamState = 'WARNING';
      clamCycleTick = 0;
    } else if (clamState == 'WARNING' && clamCycleTick >= 2) {
      clamState = 'CLOSED';
      clamCycleTick = 0;
      if (diverSlotId == 'B1_2') {
        handleMiss();
        return;
      }
    } else if (clamState == 'CLOSED' && clamCycleTick >= 3) {
      clamState = 'OPEN_PEARL';
      clamCycleTick = 0;
    } else if (clamState == 'OPEN_EMPTY' && clamCycleTick >= 3) {
      clamState = 'OPEN_PEARL';
      clamCycleTick = 0;
    }
    if (diverSlotId != 'T0_0' && mode != Mode.training) {
      oxygenDrainCounter++;
      if (oxygenDrainCounter >= (mode == Mode.gameB ? 3 : 4)) {
        oxygenDrainCounter = 0;
        oxygen = math.max(0, oxygen - 1);
        if (oxygen <= 2 && oxygen > 0) sound.playLowOxygen();
        if (oxygen == 0) {
          handleMiss();
          return;
        }
      }
    }
    checkHazardCollision();
  }

  void checkHazardCollision() {
    if (mode == Mode.training) return;
    final s = diverSlots[diverSlotId];
    if (s != null && s.tentacleZone != null && tentacles[s.tentacleZone![0]].len >= s.tentacleZone![1]) handleMiss();
  }

  void handleMiss() {
    misses++;
    captureFlashTimer = 850;
    bagPearls = 0;
    sound.playMiss();
    host.haptic('error');
    timeouts.set(_now, 800, () {
      if (misses >= 3) {
        mode = Mode.gameOver;
        _ui();
        sound.playGameOver();
        host.gameOver(score, (_now - _runStartMs).round(), lastPlayMode);
      } else if (mode == Mode.gameA || mode == Mode.gameB) {
        diverSlotId = 'T0_0';
        oxygen = 6;
        oxygenDrainCounter = 0;
      }
    });
  }

  @override
  void update(double now) {
    _now = now;
    timeouts.fire(now);
    _lastFrameTime ??= now;
    final dt = math.min(100.0, now - _lastFrameTime!);
    _lastFrameTime = now;
    double dec(double t) => t > 0 ? math.max(0.0, t - dt) : t;
    aclFlashTimer = dec(aclFlashTimer);
    grabTimer = dec(grabTimer);
    depositFlashTimer = dec(depositFlashTimer);
    captureFlashTimer = dec(captureFlashTimer);
    bonusFlashTimer = dec(bonusFlashTimer);
    levelUpFlashTimer = dec(levelUpFlashTimer);
    newRecordFlashTimer = dec(newRecordFlashTimer);
    maxFinaleTimer = dec(maxFinaleTimer);
    if (_active) {
      tickAccumulator += dt;
      final startMs = mode == Mode.gameB ? 620 : 780;
      final floorMs = mode == Mode.gameB ? 210 : 250;
      final p = math.min(1.0, score / 1600);
      final eased = p * p * (3 - 2 * p);
      final interval = mode == Mode.training ? 650 : (startMs - (startMs - floorMs) * eased).round();
      if (tickAccumulator >= interval) {
        tickAccumulator -= interval;
        advanceGameTick();
        if (mode == Mode.training) {
          demoStep = (demoStep + 1) % _demoRoute.length;
          diverSlotId = _demoRoute[demoStep];
          if (diverSlotId == 'B1_2') triggerGrabPearl();
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 750) {
        demoTimer = 0;
        demoStep = (demoStep + 1) % _demoRoute.length;
        diverSlotId = _demoRoute[demoStep];
        for (final t in tentacles) {
          t.len = (t.len + 1) % 3;
        }
      }
    }
  }

  void _drawDiver(Ctx2D ctx, double x, double y, double W, double H, bool act, bool grb, int fac, int pearls) {
    final s = math.min(W, H) * 0.0044;
    drawSegment(ctx, act, (c) {
      c.save();
      c.translate(x, y);
      c.scale(fac * s, s);
      c.beginPath();
      c.roundRect(-10, -5, 20, 10, 5);
      c.fill();
      c.fillRect(-8, -10, 13, 4);
      c.beginPath();
      c.arc(11, -4, 6.5, 0, math.pi * 2);
      c.fill();
      c.lineWidth = 3.5;
      c.beginPath();
      c.moveTo(-9, 1);
      c.lineTo(-21, -3);
      c.moveTo(-8, 4);
      c.lineTo(-20, 8);
      if (grb) {
        c.moveTo(8, 2);
        c.lineTo(25, 5);
      } else {
        c.moveTo(6, 3);
        c.lineTo(14, 8);
      }
      c.stroke();
      c.restore();
      if (act && pearls > 0) {
        for (var p = 0; p < pearls; p++) {
          c.beginPath();
          c.arc(x - 10 + p * 5, y - H * 0.095, 2.2, 0, math.pi * 2);
          c.fill();
        }
      }
    }, diverPalette);
  }

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) => screen == 0 ? _renderTop(ctx, W, H) : _renderBottom(ctx, W, H);

  void _renderTop(Ctx2D ctx, double W, double H) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, diverPalette);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.42)';
    ctx.lineWidth = math.max(2.0, W * 0.0038);
    ctx.beginPath();
    for (var wx = W * 0.04; wx <= W * 0.96; wx += W * 0.04) {
      ctx.moveTo(wx, H * 0.56);
      ctx.quadraticCurveTo(wx + W * 0.02, H * 0.52, wx + W * 0.04, H * 0.56);
    }
    ctx.stroke();
    ctx.restore();
    seg(forceAll || mode == Mode.gameA, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME A', W * 0.04, H * 0.14);
    });
    seg(forceAll || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME B', W * 0.04, H * 0.23);
    });
    seg(forceAll || mode == Mode.time, (c) {
      c.font = '900 ${(H * 0.072).floor()}px "Orbitron", sans-serif';
      c.fillText('TIME', W * 0.22, H * 0.14);
    });
    seg(forceAll || mode == Mode.gameA || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.072).floor()}px "Orbitron", sans-serif';
      c.fillText('LV.$level', W * 0.22, H * 0.23);
    });
    var disp = score.toString().padLeft(4, ' ');
    var colon = false;
    if (mode == Mode.time && !forceAll) {
      final d = clock();
      disp = '${d.hour.toString().padLeft(2, '0')}${d.minute.toString().padLeft(2, '0')}';
      colon = d.second % 2 == 0;
    } else if (forceAll) {
      disp = '8888';
      colon = true;
    }
    for (var i = 0; i < 4; i++) {
      drawSevenSegmentDigit(
          ctx, W * 0.39 + i * (W * 0.038 * 1.32) + (i >= 2 ? W * 0.009 : 0), H * 0.075, W * 0.038, H * 0.165, disp[i], diverPalette, 2);
    }
    seg(colon, (c) {
      final cx = W * 0.39 + W * 0.038 * 2.65;
      c.beginPath();
      c.arc(cx, H * 0.128, 2.5, 0, math.pi * 2);
      c.arc(cx, H * 0.188, 2.5, 0, math.pi * 2);
      c.fill();
    });
    seg(forceAll || misses > 0, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron", sans-serif';
      c.fillText('MISS', W * 0.72, H * 0.14);
    });
    for (var m = 0; m < 3; m++) {
      seg(forceAll || m < misses, (c) {
        c.beginPath();
        c.arc(W * 0.735 + m * W * 0.068, H * 0.22, mn * 0.042, 0, math.pi * 2);
        c.fill();
      });
    }
    seg(true, (c) {
      c.font = '900 ${(H * 0.07).floor()}px "Orbitron", sans-serif';
      c.fillText('O₂', W * 0.84, H * 0.44);
    });
    for (var o = 0; o < 6; o++) {
      seg(forceAll || o < oxygen, (c) {
        c.beginPath();
        c.arc(W * 0.895, H * 0.86 - o * H * 0.088, mn * 0.032, 0, math.pi * 2);
        c.fill();
      });
    }
    seg(true, (c) {
      final bx = W * 0.14, by = H * 0.51;
      c.beginPath();
      c.moveTo(bx - W * 0.08, by - H * 0.04);
      c.lineTo(bx + W * 0.09, by - H * 0.04);
      c.lineTo(bx + W * 0.06, by + H * 0.06);
      c.lineTo(bx - W * 0.06, by + H * 0.06);
      c.fill();
      c.fillRect(bx - W * 0.05, by - H * 0.14, W * 0.06, H * 0.10);
    });
    seg(forceAll || depositFlashTimer > 0 || bonusFlashTimer > 0, (c) {
      c.font = '900 ${(H * 0.08).floor()}px "Orbitron", sans-serif';
      c.fillText('* +PEARL! *', W * 0.185, H * 0.38);
    });
    final banner = maxFinaleTimer > 0
        ? '* 9999 MAX! *'
        : (newRecordFlashTimer > 0 ? '* NEW RECORD *' : (levelUpFlashTimer > 0 ? '^ LEVEL $level! ^' : ''));
    seg(forceAll || banner != '', (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron", sans-serif';
      c.textAlign = 'center';
      c.fillText(banner.isNotEmpty ? banner : '* NEW RECORD *', W * 0.52, H * 0.36);
      c.textAlign = 'left';
    });
    diverSlots.forEach((id, s) {
      if (s.screen == 'TOP') {
        _drawDiver(ctx, W * s.nx, H * s.ny, W, H, forceAll || (mode != Mode.gameOver && diverSlotId == id), false, diverFacing, bagPearls);
      }
    });
  }

  void _renderBottom(Ctx2D ctx, double W, double H) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, diverPalette);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.42)';
    ctx.lineWidth = math.max(2.0, W * 0.0038);
    ctx.beginPath();
    ctx.moveTo(W * 0.03, H * 0.90);
    ctx.lineTo(W * 0.97, H * 0.90);
    ctx.stroke();
    ctx.restore();
    seg(true, (c) {
      c.save();
      c.translate(W * 0.13, H * 0.56);
      final s = mn * 0.0052;
      c.scale(s, s);
      c.beginPath();
      c.arc(0, -10, 20, math.pi * 0.85, math.pi * 0.15);
      c.lineTo(14, 14);
      c.lineTo(-14, 14);
      c.fill();
      c.restore();
    });
    const tPaths = [
      [[0.22, 0.42], [0.31, 0.36], [0.40, 0.31]],
      [[0.25, 0.58], [0.42, 0.64], [0.56, 0.48]],
      [[0.23, 0.76], [0.35, 0.76], [0.46, 0.78]],
    ];
    for (var ti = 0; ti < tPaths.length; ti++) {
      final nodes = tPaths[ti];
      for (var si = 0; si < nodes.length; si++) {
        final pt = nodes[si];
        seg(forceAll || si < tentacles[ti].len, (c) {
          c.beginPath();
          c.arc(W * pt[0], H * pt[1], mn * (0.048 - si * 0.006), 0, math.pi * 2);
          c.fill();
        });
      }
    }
    final cx = W * 0.85, cy = H * 0.78, cs = mn * 0.005;
    final closed = clamState == 'CLOSED' && !forceAll;
    seg(true, (c) {
      c.save();
      c.translate(cx, cy);
      c.scale(cs, cs);
      c.beginPath();
      c.ellipse(0, 6, 20, 8, 0, 0, math.pi);
      c.fill();
      c.beginPath();
      if (closed) {
        c.ellipse(0, 1, 20, 9, 0, math.pi, 0);
      } else {
        c.translate(18, 2);
        c.rotate(0.8);
        c.ellipse(-18, -4, 20, 8, 0, math.pi, 0);
      }
      c.fill();
      c.restore();
    });
    seg(forceAll || clamState == 'OPEN_PEARL' || clamState == 'WARNING', (c) {
      c.beginPath();
      c.arc(cx - W * 0.015, cy - H * 0.02, mn * 0.036, 0, math.pi * 2);
      c.fill();
    });
    diverSlots.forEach((id, s) {
      if (s.screen == 'BOTTOM') {
        final act = forceAll || (mode != Mode.gameOver && diverSlotId == id);
        _drawDiver(ctx, W * s.nx, H * s.ny, W, H, act, grabTimer > 0 && act, diverFacing, bagPearls);
      }
    });
    if (mode == Mode.gameOver) {
      ctx.save();
      ctx.fillStyle = 'rgba(156,165,139,0.90)';
      ctx.roundRect(W * 0.22, H * 0.30, W * 0.56, H * 0.38, 8);
      ctx.fill();
      ctx.strokeStyle = '#181e15';
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.fillStyle = '#181e15';
      ctx.textAlign = 'center';
      ctx.font = '900 ${(H * 0.11).floor()}px "Orbitron", sans-serif';
      ctx.fillText('GAME OVER', W * 0.5, H * 0.48);
      ctx.font = '700 ${(H * 0.062).floor()}px "Noto Sans TC", sans-serif';
      ctx.fillText('HIGH SCORE: $highScore', W * 0.5, H * 0.61);
      ctx.restore();
    }
  }

  @override
  List<Object?> snapshot() => [
        mode, score, level, misses, diverSlotId, diverFacing, grabTimer, bagPearls, oxygen, oxygenDrainCounter,
        clamState, clamCycleTick, tentacles.map((t) => [t.len, t.dir]).toList(), depositFlashTimer, captureFlashTimer,
        bonusFlashTimer, levelUpFlashTimer, newRecordFlashTimer, maxFinaleTimer, aclFlashTimer, tickAccumulator,
        tickCount, demoStep, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'UP':
        moveDiver('up');
      case 'DOWN':
        moveDiver('down');
      case 'LEFT':
        moveDiver('left');
      case 'RIGHT':
        moveDiver('right');
      case 'ACTION':
        idle ? startGame(lastPlayMode) : triggerGrabPearl();
      case 'START':
        if (idle) startGame(lastPlayMode);
      case 'GAME_A':
        startGame(Mode.gameA);
      case 'GAME_B':
        startGame(Mode.gameB);
      case 'TIME':
        enterTimeMode();
      case 'ACL':
        aclReset();
      case 'SOUND':
        sound.muted = !sound.muted;
        _ui();
      case 'TRAINING':
        startGame(Mode.training);
    }
  }
}
