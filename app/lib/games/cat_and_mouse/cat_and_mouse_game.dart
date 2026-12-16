// Dart port of cat-and-mouse-gw.html (CatAndMouseGame). Statement order,
// arithmetic and random-call order intentionally mirror the JavaScript so a
// recorded trace of the original can be replayed 1:1 (see tool/ and test/).
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

class Lane {
  static const topLeft = 0, bottomLeft = 1, topRight = 2, bottomRight = 3;
}

const int maxSteps = 5;

class Mouse {
  Mouse(this.lane, this.step, this.isGolden);
  int lane;
  int step;
  bool isGolden;
}

class CatSound extends PiezoEngine {
  CatSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 780 : 640, 0.028, 'square', 0.045);
  void playMove() => playTone(1320, 0.032, 'square', 0.06);
  void playCatch() {
    playTone(1568, 0.045, 'square', 0.09, 0);
    playTone(2093, 0.075, 'square', 0.1, 0.05);
  }

  void _seq(List<num> notes, double Function(int i) dur, double vol, double step) {
    for (var i = 0; i < notes.length; i++) {
      playTone(notes[i].toDouble(), dur(i), 'square', vol, i * step);
    }
  }

  void playBonus() => _seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.065);
  void playNewRecord() => _seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => _seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => _seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(320, 0.12, 'sawtooth', 0.11, 0);
    playTone(210, 0.24, 'sawtooth', 0.12, 0.13);
  }

  void playStart() => _seq([523, 659, 784, 1046], (_) => 0.065, 0.08, 0.07);
  void playGameOver() => _seq([784, 659, 523, 392, 330], (_) => 0.11, 0.09, 0.12);
}

class CatAndMouseGame implements GameCore {
  CatAndMouseGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
    this.onHardwarePress,
  });

  final CatSound sound;
  final HostEvents host;
  final RandomFn random;
  final DateTime Function() clock;
  final void Function(int)? onSaveHighScore;

  /// Mode/button LEDs changed (replaces updateModeButtonsUI DOM toggles).
  final void Function()? onUiChanged;

  /// Training bot pressed a hardware button (id: btnUp/btnDown/btnLeft/btnRight).
  final void Function(String id)? onHardwarePress;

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
  int catLane = Lane.bottomLeft;
  double catSwipeTimer = 0;
  int catSwipeLane = -1;
  List<Mouse> mice = [];
  double bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double trainingRemainingMs = 0;
  String trainingHint = '';
  double tickAccumulator = 0;
  int tickCount = 0;
  int spawnCooldown = 1;
  double? _lastFrameTime;
  double demoTimer = 0;
  double _runStartMs = 0;
  double _now = 0;

  void _ui() => onUiChanged?.call();

  void startGame(String m) {
    sound.init();
    mode = m;
    if (m != Mode.training) lastPlayMode = m;
    score = 0;
    level = 1;
    newRecordBrokenThisRun = false;
    misses = 0;
    mice = [];
    catLane = Lane.bottomLeft;
    tickAccumulator = 0;
    tickCount = 0;
    spawnCooldown = 0;
    _runStartMs = _now;
    if (m == Mode.training) {
      trainingRemainingMs = 30000;
      trainingHint = 'DEMO: WATCH BUTTONS!';
      mice.add(Mouse(Lane.topLeft, 1, false));
      spawnCooldown = 3;
    }
    _ui();
    sound.playStart();
    host.haptic('medium');
  }

  void enterTimeMode() {
    sound.init();
    mode = Mode.time;
    trainingRemainingMs = 0;
    trainingHint = '';
    mice = [Mouse(Lane.topLeft, 1, false), Mouse(Lane.bottomRight, 2, true)];
    misses = 0;
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    mice = [];
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  void moveCat(String dir, [bool isBot = false]) {
    if (mode != Mode.gameA && mode != Mode.gameB && !(isBot && mode == Mode.training)) return;
    if (isBot) {
      onHardwarePress?.call(dir == 'UP' ? 'btnUp' : (dir == 'DOWN' ? 'btnDown' : (dir == 'LEFT' ? 'btnLeft' : 'btnRight')));
      host.haptic('light');
    }
    var nr = (catLane == Lane.topRight || catLane == Lane.bottomRight);
    var nb = (catLane == Lane.bottomLeft || catLane == Lane.bottomRight);
    if (dir == 'UP') nb = false;
    if (dir == 'DOWN') nb = true;
    if (dir == 'LEFT') nr = false;
    if (dir == 'RIGHT') nr = true;
    final nl = (nr ? 2 : 0) + (nb ? 1 : 0);
    if (nl != catLane) {
      catLane = nl;
      sound.playMove();
    }
    for (var i = mice.length - 1; i >= 0; i--) {
      if (i < mice.length && mice[i].lane == catLane && mice[i].step == maxSteps - 1) catchMouseAtIndex(i);
    }
  }

  void catchMouseAtIndex(int idx) {
    final c = mice.removeAt(idx);
    if (mode == Mode.training) {
      catSwipeTimer = 240;
      catSwipeLane = c.lane;
      sound.playCatch();
      return;
    }
    final clearStep = score >= 1000 ? 500 : 300;
    final prev = score;
    final pH = prev ~/ clearStep;
    final pLv = math.min(9, 1 + prev ~/ 120);
    score = math.min(9999, score + (c.isGolden ? 30 : 10));
    final nH = score ~/ clearStep;
    final nLv = math.min(9, 1 + score ~/ 120);
    level = nLv;
    catSwipeTimer = 220;
    catSwipeLane = c.lane;
    host.haptic(c.isGolden ? 'success' : 'medium');
    host.score({'score': score, 'golden': c.isGolden});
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
    } else if (c.isGolden) {
      bonusFlashTimer = 450;
      if (newRecordFlashTimer <= 0 && levelUpFlashTimer <= 0) sound.playBonus();
    } else if (newRecordFlashTimer <= 0 && levelUpFlashTimer <= 0 && maxFinaleTimer <= 0) {
      sound.playCatch();
    }
  }

  int getBalancedTickInterval() {
    if (mode == Mode.training) return 680;
    final startMs = mode == Mode.gameB ? 580 : 740;
    final floorMs = mode == Mode.gameB ? 165 : 190;
    final progress = math.min(1.0, score / 1600);
    final eased = progress * progress * (3 - 2 * progress);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void planTrainingStep() {
    if (mice.isEmpty) return;
    Mouse urgent = mice[0];
    for (final m in mice) {
      if (m.step > urgent.step) urgent = m; // stable: first max wins
    }
    if (urgent.step < 2) return;
    final curR = (catLane == 2 || catLane == 3), curB = (catLane == 1 || catLane == 3);
    final tgtR = (urgent.lane == 2 || urgent.lane == 3), tgtB = (urgent.lane == 1 || urgent.lane == 3);
    if (curB != tgtB) {
      final d = tgtB ? 'DOWN' : 'UP';
      trainingHint = 'PRESS [$d]';
      moveCat(d, true);
    } else if (curR != tgtR) {
      final d = tgtR ? 'RIGHT' : 'LEFT';
      trainingHint = 'PRESS [$d]';
      moveCat(d, true);
    }
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    for (var i = mice.length - 1; i >= 0; i--) {
      if (i >= mice.length) continue;
      final m = mice[i];
      m.step++;
      if (m.step == maxSteps - 1 && m.lane == catLane) {
        catchMouseAtIndex(i);
        continue;
      }
      if (m.step >= maxSteps) {
        mice.removeAt(i);
        if (mode != Mode.training) {
          misses++;
          sound.playMiss();
          host.haptic('error');
          if (misses >= 3) {
            mode = Mode.gameOver;
            _ui();
            sound.playGameOver();
            host.gameOver(score, (_now - _runStartMs).round(), lastPlayMode);
            return;
          }
        }
      }
    }
    if (spawnCooldown > 0) {
      spawnCooldown--;
    } else {
      final maxSim = mode == Mode.training
          ? 2
          : (score >= 1000 ? 4 : (mode == Mode.gameB ? math.min(4, 2 + score ~/ 120) : math.min(3, 1 + score ~/ 100)));
      if (mice.length < maxSim) {
        final targetTick = tickCount + (maxSteps - 1);
        final minBuffer = score >= 1200 ? 0 : 1;
        final hasArrivalConflict = mice.any((m) {
          final rem = (maxSteps - 1) - m.step;
          return rem >= 0 && (targetTick - (tickCount + rem)).abs() <= minBuffer;
        });
        final avail = hasArrivalConflict
            ? <int>[]
            : [0, 1, 2, 3].where((l) => !mice.any((m) => m.lane == l && m.step <= 1)).toList();
        if (avail.isNotEmpty) {
          final cl = avail[(random() * avail.length).floor()];
          mice.add(Mouse(cl, 0, random() < 0.14));
          spawnCooldown = mode == Mode.training ? 3 : (mode == Mode.gameB ? 2 : 3);
        }
      }
    }
  }

  /// [now] in milliseconds (monotonic, like requestAnimationFrame timestamps).
  @override
  void update(double now) {
    _now = now;
    _lastFrameTime ??= now; // JS initialises to performance.now() at construction
    final dt = math.min(100.0, now - _lastFrameTime!);
    _lastFrameTime = now;
    double dec(double t) => t > 0 ? math.max(0.0, t - dt) : t;
    aclFlashTimer = dec(aclFlashTimer);
    catSwipeTimer = dec(catSwipeTimer);
    bonusFlashTimer = dec(bonusFlashTimer);
    levelUpFlashTimer = dec(levelUpFlashTimer);
    newRecordFlashTimer = dec(newRecordFlashTimer);
    maxFinaleTimer = dec(maxFinaleTimer);
    if (mode == Mode.training) {
      trainingRemainingMs = math.max(0.0, trainingRemainingMs - dt);
      if (trainingRemainingMs <= 0) enterTimeMode();
    }
    if (mode == Mode.gameA || mode == Mode.gameB || mode == Mode.training) {
      tickAccumulator += dt;
      final interval = getBalancedTickInterval();
      if (tickAccumulator >= interval) {
        tickAccumulator -= interval;
        advanceGameTick();
        if (mode == Mode.training) planTrainingStep();
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 750) {
        demoTimer = 0;
        for (final m in mice) {
          m.step = (m.step + 1) % maxSteps;
          if (m.step == maxSteps - 1) {
            catLane = m.lane;
            catSwipeTimer = 250;
            catSwipeLane = catLane;
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- render
  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.42)';
    ctx.fillStyle = 'rgba(32,38,28,0.35)';
    ctx.lineWidth = math.max(2.0, W * 0.004);
    ctx.beginPath();
    ctx.moveTo(W * 0.04, H * 0.43);
    ctx.lineTo(W * 0.37, H * 0.43);
    ctx.moveTo(W * 0.04, H * 0.80);
    ctx.lineTo(W * 0.37, H * 0.80);
    ctx.moveTo(W * 0.63, H * 0.43);
    ctx.lineTo(W * 0.96, H * 0.43);
    ctx.moveTo(W * 0.63, H * 0.80);
    ctx.lineTo(W * 0.96, H * 0.80);
    ctx.moveTo(W * 0.41, H * 0.66);
    ctx.lineTo(W * 0.59, H * 0.66);
    ctx.stroke();
    for (final h in [
      [W * 0.075, H * 0.43],
      [W * 0.075, H * 0.80],
      [W * 0.925, H * 0.43],
      [W * 0.925, H * 0.80],
    ]) {
      ctx.beginPath();
      ctx.arc(h[0], h[1], mn * 0.065, math.pi, 0);
      ctx.fill();
    }
    ctx.restore();

    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    drawSegment(ctx, forceAll || mode == Mode.gameA, (c) {
      c.font = '900 ${(H * 0.048).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME A', W * 0.05, H * 0.11);
    });
    drawSegment(ctx, forceAll || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.048).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME B', W * 0.05, H * 0.168);
    });
    drawSegment(ctx, forceAll || mode == Mode.time, (c) {
      c.font = '900 ${(H * 0.045).floor()}px "Orbitron", sans-serif';
      c.fillText('TIME', W * 0.23, H * 0.11);
    });
    drawSegment(ctx, forceAll || mode == Mode.training, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron", sans-serif';
      c.fillText(mode == Mode.training ? 'DEMO' : 'LV.$level', W * 0.23, H * 0.168);
    });

    var disp = score.toString().padLeft(4, ' ');
    var colon = false;
    if (mode == Mode.training && !forceAll) {
      final s = (trainingRemainingMs / 1000).ceil();
      disp = '00${s.toString().padLeft(2, '0')}';
      colon = true;
    } else if (mode == Mode.time && !forceAll) {
      final d = clock();
      disp = '${d.hour.toString().padLeft(2, '0')}${d.minute.toString().padLeft(2, '0')}';
      colon = d.second % 2 == 0;
    } else if (forceAll) {
      disp = '8888';
      colon = true;
    }
    for (var i = 0; i < 4; i++) {
      drawSevenSegmentDigit(ctx, W * 0.405 + i * (W * 0.042 * 1.32) + (i >= 2 ? W * 0.01 : 0), H * 0.065, W * 0.042,
          H * 0.105, disp[i]);
    }
    drawSegment(ctx, colon, (c) {
      final cx = W * 0.405 + W * 0.042 * 2.66;
      c.beginPath();
      c.arc(cx, H * 0.098, 2.5, 0, math.pi * 2);
      c.arc(cx, H * 0.136, 2.5, 0, math.pi * 2);
      c.fill();
    });
    drawSegment(ctx, forceAll || misses > 0, (c) {
      c.font = '900 ${(H * 0.046).floor()}px "Orbitron", sans-serif';
      c.fillText('MISS', W * 0.72, H * 0.11);
    });
    for (var m = 0; m < 3; m++) {
      drawSegment(ctx, forceAll || m < misses, (c) {
        final mx = W * 0.735 + m * W * 0.068, my = H * 0.165, mr = mn * 0.026;
        c.beginPath();
        c.arc(mx, my, mr, 0, math.pi * 2);
        c.fill();
      });
    }
    drawSegment(ctx, true, (c) {
      final cx = W * 0.5, cy = H * 0.56, cw = W * 0.13, ch = H * 0.16;
      c.beginPath();
      c.moveTo(cx - cw * 0.5, cy + ch * 0.45);
      c.lineTo(cx + cw * 0.5, cy + ch * 0.45);
      c.lineTo(cx + cw * 0.42, cy - ch * 0.15);
      c.lineTo(cx - cw * 0.25, cy - ch * 0.48);
      c.fill();
    });

    final banner = mode == Mode.training && trainingHint.isNotEmpty
        ? trainingHint
        : (maxFinaleTimer > 0
            ? '* 9999 MAX! *'
            : (newRecordFlashTimer > 0 ? '* NEW RECORD *' : (levelUpFlashTimer > 0 ? '^ LEVEL $level! ^' : '')));
    drawSegment(ctx, forceAll || banner != '', (c) {
      c.font = '900 ${(H * 0.046).floor()}px "Orbitron", sans-serif';
      c.textAlign = 'center';
      c.fillText(banner.isNotEmpty ? banner : '* NEW RECORD *', W * 0.5, H * 0.27);
      c.textAlign = 'left';
    });

    for (var lane = 0; lane < 4; lane++) {
      final isR = (lane == 2 || lane == 3), isB = (lane == 1 || lane == 3);
      final act = forceAll || (mode != Mode.gameOver && catLane == lane);
      final sw = forceAll || (catSwipeTimer > 0 && catSwipeLane == lane);
      drawSegment(ctx, act, (c) {
        c.save();
        c.translate(isR ? W * 0.625 : W * 0.375, isB ? H * 0.725 : H * 0.355);
        c.scale((isR ? 1 : -1) * mn * 0.0031, mn * 0.0031);
        c.beginPath();
        c.roundRect(-12, -4, 22, 24, 8);
        c.fill();
        c.beginPath();
        c.arc(2, -13, 11, 0, math.pi * 2);
        c.fill();
        c.beginPath();
        c.moveTo(-7, -18);
        c.lineTo(-5, -29);
        c.lineTo(1, -21);
        c.moveTo(3, -21);
        c.lineTo(9, -29);
        c.lineTo(11, -18);
        c.fill();
        c.lineWidth = 4;
        c.beginPath();
        c.moveTo(7, 2);
        c.lineTo(sw ? 24 : 15, sw ? -6 : 7);
        c.stroke();
        c.restore();
      });
      for (var step = 0; step < maxSteps; step++) {
        Mouse? fm;
        for (final m in mice) {
          if (m.lane == lane && m.step == step) {
            fm = m;
            break;
          }
        }
        final mAct = forceAll || fm != null;
        final p = step / (maxSteps - 1);
        final mx = isR ? W * 0.89 - p * (W * 0.23) : W * 0.11 + p * (W * 0.23);
        final my = isB ? H * 0.765 : H * 0.395;
        final lb = step % 2 == 0 ? 2.0 : -2.0;
        drawSegment(ctx, mAct, (c) {
          c.save();
          c.translate(mx, my);
          c.scale((isR ? -1 : 1) * mn * 0.0028, mn * 0.0028);
          c.beginPath();
          c.moveTo(-14, 7);
          c.quadraticCurveTo(-4, -9, 10, -2);
          c.lineTo(10, 7);
          c.closePath();
          c.fill();
          c.beginPath();
          c.moveTo(7, -3);
          c.lineTo(22, 3);
          c.lineTo(8, 7);
          c.closePath();
          c.fill();
          c.beginPath();
          c.arc(4, -7, 5.5, 0, math.pi * 2);
          c.arc(9, -6, 4.5, 0, math.pi * 2);
          c.fill();
          c.fillStyle = '#97a086';
          c.beginPath();
          c.arc(13, 1.5, 1.5, 0, math.pi * 2);
          c.fill();
          c.lineWidth = 2.2;
          c.lineCap = 'round';
          c.beginPath();
          c.moveTo(-13, 5);
          c.bezierCurveTo(-22, 6, -22, -7 + lb, -30, -3 - lb);
          c.moveTo(-6, 7);
          c.lineTo(-8 + lb, 11);
          c.moveTo(5, 7);
          c.lineTo(7 - lb, 11);
          c.stroke();
          c.restore();
        });
      }
    }
    if (mode == Mode.gameOver) {
      ctx.save();
      ctx.fillStyle = 'rgba(156,165,139,0.9)';
      ctx.roundRect(W * 0.24, H * 0.43, W * 0.52, H * 0.25, 8);
      ctx.fill();
      ctx.strokeStyle = '#191f16';
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.fillStyle = '#191f16';
      ctx.textAlign = 'center';
      ctx.font = '900 ${(H * 0.072).floor()}px "Orbitron", sans-serif';
      ctx.fillText('GAME OVER', W * 0.5, H * 0.54);
      ctx.font = '700 ${(H * 0.04).floor()}px "Noto Sans TC", sans-serif';
      ctx.fillText('HIGH SCORE: $highScore', W * 0.5, H * 0.625);
      ctx.restore();
    }
  }

  // ----------------------------------------------------------------- input
  /// Logical actions (mapped from keyboard/gamepad/touch by the input layer).
  @override
  int get screens => 1;

  @override
  bool get muted => sound.muted;

  @override
  List<Object?> snapshot() => [
        mode, score, level, misses, catLane, mice.map((m) => [m.lane, m.step, m.isGolden ? 1 : 0]).toList(),
        tickAccumulator, tickCount, spawnCooldown, catSwipeTimer, catSwipeLane, bonusFlashTimer, levelUpFlashTimer,
        newRecordFlashTimer, maxFinaleTimer, aclFlashTimer, trainingRemainingMs, trainingHint, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    switch (action) {
      case 'UP':
      case 'DOWN':
      case 'LEFT':
      case 'RIGHT':
        moveCat(action);
        break;
      case 'START':
        if (mode == Mode.time || mode == Mode.gameOver) startGame(lastPlayMode);
        break;
      case 'GAME_A':
        startGame(Mode.gameA);
        break;
      case 'GAME_B':
        startGame(Mode.gameB);
        break;
      case 'TIME':
        enterTimeMode();
        break;
      case 'ACL':
        aclReset();
        break;
      case 'SOUND':
        sound.muted = !sound.muted;
        _ui();
        break;
      case 'TRAINING':
        startGame(Mode.training);
        break;
    }
  }
}
