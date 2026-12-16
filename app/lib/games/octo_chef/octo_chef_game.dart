// Dart port of octo-chef-gw.html (OctoChefGame). Mirrors the JS statement order.
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const chefPalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');
const foodTypes = ['SAUSAGE', 'EGG', 'FISH'];

class Food {
  Food(this.lane, this.y, this.dir, this.bounces, this.type);
  int lane, y, dir, bounces;
  String type;
}

class ChefSound extends PiezoEngine {
  ChefSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 740 : 620, 0.026, 'square', 0.042);
  void playMove() => playTone(1180, 0.028, 'square', 0.055);
  void playPanSwing() => playTone(920, 0.035, 'square', 0.055);
  void playBounce(int s) {
    final b = s == 1 ? 1318.0 : 1661.0;
    playTone(b, 0.045, 'square', 0.085, 0);
    playTone(b * 1.25, 0.055, 'square', 0.085, 0.045);
  }

  void playServe() => seq([1046, 1318, 1568, 2093], (_) => 0.05, 0.09, 0.045);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(290, 0.11, 'sawtooth', 0.11, 0);
    playTone(195, 0.24, 'sawtooth', 0.12, 0.12);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 311], (_) => 0.11, 0.09, 0.11);
}

class OctoChefGame implements GameCore {
  OctoChefGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
    this.onHardwarePress,
  });

  final ChefSound sound;
  final HostEvents host;
  final RandomFn random;
  final DateTime Function() clock;
  final void Function(int)? onSaveHighScore;
  final void Function()? onUiChanged;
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
  int chefLane = 1;
  double panFlipTimer = 0, serveTossTimer = 0;
  int octoActiveLane = 0;
  double octoTossTimer = 0;
  List<Food> foods = [];
  int dogSnapLane = -1;
  double dogSnapTimer = 0;
  double trainingRemainingMs = 0;
  String trainingHint = '';
  double bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0;
  int spawnCooldown = 0;
  double? _lastFrameTime;
  double demoTimer = 0;
  double _runStartMs = 0, _now = 0;

  void _ui() => onUiChanged?.call();
  void _pressBtn(String id) {
    onHardwarePress?.call(id);
    host.haptic('light');
  }

  @override
  int get screens => 1;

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
    foods = [];
    chefLane = 1;
    tickAccumulator = 0;
    tickCount = 0;
    spawnCooldown = 0;
    _runStartMs = _now;
    if (m == Mode.training) {
      trainingRemainingMs = 30000;
      trainingHint = 'SEAR WITH [FLIP] -> [SERVE]!';
      foods.add(Food(1, 1, 1, 0, 'FISH'));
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
    misses = 0;
    foods = [Food(0, 1, 1, 0, 'SAUSAGE'), Food(2, 2, -1, 2, 'FISH')];
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    foods = [];
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  bool get _playing => mode == Mode.gameA || mode == Mode.gameB;

  void moveChef(int d, [bool isBot = false]) {
    if (!_playing && !(isBot && mode == Mode.training)) return;
    final n = math.max(0, math.min(3, chefLane + d));
    if (n != chefLane) {
      if (isBot) _pressBtn(d < 0 ? 'btnLeft' : 'btnRight');
      chefLane = n;
      sound.playMove();
      tryCatchAtPan(false);
    }
  }

  void triggerFlipAction([bool isBot = false]) {
    if (!_playing && !(isBot && mode == Mode.training)) return;
    if (isBot) _pressBtn('btnFlip');
    panFlipTimer = 210;
    sound.playPanSwing();
    tryCatchAtPan(true);
  }

  void triggerServeAction([bool isBot = false]) {
    if (!_playing && !(isBot && mode == Mode.training)) return;
    if (isBot) _pressBtn('btnServe');
    panFlipTimer = 220;
    var acted = false;
    for (var i = foods.length - 1; i >= 0; i--) {
      if (i >= foods.length) continue;
      final f = foods[i];
      if (f.lane == chefLane && (f.y == 3 || f.y == 2)) {
        if (f.bounces >= 2) {
          completeServeFood(i);
          acted = true;
        } else {
          bounceFood(f, false);
          acted = true;
        }
      }
    }
    if (!acted) sound.playPanSwing();
  }

  void tryCatchAtPan(bool activeFlip) {
    for (var i = foods.length - 1; i >= 0; i--) {
      if (i >= foods.length) continue;
      final f = foods[i];
      if (f.lane != chefLane) continue;
      final hit = (f.y == 3 && f.dir == 1) || (activeFlip && f.y == 2 && f.dir == 1);
      if (hit) bounceFood(f, activeFlip);
    }
  }

  void bounceFood(Food food, [bool isHighHeatSear = false]) {
    final alreadyCooked = food.bounces >= 2;
    final cookGain = isHighHeatSear ? 2 : 1;
    food.bounces = math.min(2, food.bounces + cookGain);
    food.dir = -1;
    food.y = math.max(1, food.y - 1);
    panFlipTimer = 190;
    if (mode != Mode.training && !alreadyCooked) addScore(isHighHeatSear ? 10 : 5, {'sear': isHighHeatSear});
    sound.playBounce(food.bounces);
  }

  void completeServeFood(int idx) {
    foods.removeAt(idx);
    serveTossTimer = 340;
    panFlipTimer = 220;
    if (mode != Mode.training) {
      host.haptic('success');
      addScore(20, {'serve': true});
    }
    sound.playServe();
  }

  void addScore(int pts, Map<String, Object?> flags) {
    final clearStep = score >= 1000 ? 500 : 300;
    final prev = score;
    final pH = prev ~/ clearStep;
    final pLv = math.min(9, 1 + prev ~/ 120);
    score = math.min(9999, score + pts);
    final nH = score ~/ clearStep;
    final nLv = math.min(9, 1 + score ~/ 120);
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

  int getBalancedTickInterval() {
    if (mode == Mode.training) return 680;
    final startMs = mode == Mode.gameB ? 560 : 720;
    final floorMs = mode == Mode.gameB ? 165 : 190;
    final progress = math.min(1.0, score / 1600);
    final eased = progress * progress * (3 - 2 * progress);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void planTrainingStep() {
    if (foods.isEmpty) return;
    var target = foods[0];
    for (final f in foods) {
      if (f.y > target.y) target = f;
    }
    if (chefLane != target.lane) {
      final dir = target.lane > chefLane ? 1 : -1;
      trainingHint = 'MOVE [${dir > 0 ? 'RIGHT' : 'LEFT'}]';
      moveChef(dir, true);
    } else if (target.bounces >= 2 && target.y >= 2) {
      trainingHint = 'COOKED! PRESS [SERVE]';
      triggerServeAction(true);
    } else if (target.y >= 2) {
      trainingHint = 'SEAR! PRESS [FLIP]';
      triggerFlipAction(true);
    }
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    for (var i = foods.length - 1; i >= 0; i--) {
      if (i >= foods.length) continue;
      final f = foods[i];
      if (f.dir == -1) {
        f.y--;
        if (f.y <= 0) {
          f.y = 0;
          f.dir = 1;
        }
      } else {
        f.y++;
        if (f.y == 3 && f.lane == chefLane) {
          bounceFood(f, false);
          continue;
        }
        if (f.y >= 4) {
          final dl = f.lane;
          foods.removeAt(i);
          if (mode != Mode.training) {
            misses++;
            dogSnapLane = dl;
            dogSnapTimer = 650;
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
    }
    if (spawnCooldown > 0) {
      spawnCooldown--;
    } else {
      final maxItems = mode == Mode.training
          ? 2
          : (score >= 1000 ? 5 : (mode == Mode.gameB ? math.min(5, 2 + score ~/ 100) : math.min(3, 1 + score ~/ 90)));
      if (foods.length < maxItems) {
        final targetLandingTick = tickCount + 3;
        final conflict = foods.any((f) {
          final rem = f.dir == 1 ? (3 - f.y) : (f.y + 3);
          return (targetLandingTick - (tickCount + rem)).abs() <= 1;
        });
        final freeLanes = conflict ? <int>[] : [0, 1, 2, 3].where((l) => !foods.any((f) => f.lane == l && f.y <= 1)).toList();
        if (freeLanes.isNotEmpty) {
          final cl = freeLanes[(random() * freeLanes.length).floor()];
          octoActiveLane = cl;
          octoTossTimer = 260;
          foods.add(Food(cl, 0, 1, 0, foodTypes[(random() * 3).floor()]));
          spawnCooldown = mode == Mode.training ? 3 : ((mode == Mode.gameB ? 1 : 2) + (random() < 0.4 ? 1 : 0));
        }
      }
    }
  }

  @override
  void update(double now) {
    _now = now;
    _lastFrameTime ??= now;
    final dt = math.min(100.0, now - _lastFrameTime!);
    _lastFrameTime = now;
    double dec(double t) => t > 0 ? math.max(0.0, t - dt) : t;
    aclFlashTimer = dec(aclFlashTimer);
    panFlipTimer = dec(panFlipTimer);
    serveTossTimer = dec(serveTossTimer);
    octoTossTimer = dec(octoTossTimer);
    dogSnapTimer = dec(dogSnapTimer);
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
      if (demoTimer >= 720) {
        demoTimer = 0;
        for (final f in foods) {
          f.y += f.dir;
          if (f.y <= 0) {
            f.y = 0;
            f.dir = 1;
          } else if (f.y >= 3) {
            f.y = 3;
            f.dir = -1;
            f.bounces = (f.bounces + 1) % 3;
            chefLane = f.lane;
            panFlipTimer = 200;
          }
        }
      }
    }
  }

  double _laneX(double W, int lane) => W * 0.17 + lane * W * 0.165;

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, chefPalette);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.38)';
    ctx.lineWidth = math.max(2.0, W * 0.0038);
    ctx.beginPath();
    ctx.moveTo(W * 0.08, H * 0.25);
    ctx.lineTo(W * 0.74, H * 0.25);
    ctx.moveTo(W * 0.04, H * 0.94);
    ctx.lineTo(W * 0.96, H * 0.94);
    ctx.moveTo(W * 0.77, H * 0.68);
    ctx.lineTo(W * 0.96, H * 0.68);
    ctx.lineTo(W * 0.96, H * 0.94);
    ctx.stroke();
    ctx.restore();
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    seg(forceAll || mode == Mode.gameA, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME A', W * 0.045, H * 0.095);
    });
    seg(forceAll || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron", sans-serif';
      c.fillText('GAME B', W * 0.045, H * 0.147);
    });
    seg(forceAll || mode == Mode.time, (c) {
      c.font = '900 ${(H * 0.042).floor()}px "Orbitron", sans-serif';
      c.fillText('TIME', W * 0.22, H * 0.095);
    });
    seg(forceAll || mode == Mode.training, (c) {
      c.font = '900 ${(H * 0.042).floor()}px "Orbitron", sans-serif';
      c.fillText(mode == Mode.training ? 'DEMO' : 'LV.$level', W * 0.22, H * 0.147);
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
      drawSevenSegmentDigit(
          ctx, W * 0.39 + i * (W * 0.04 * 1.32) + (i >= 2 ? W * 0.01 : 0), H * 0.055, W * 0.04, H * 0.098, disp[i], chefPalette);
    }
    seg(colon, (c) {
      final cx = W * 0.39 + W * 0.04 * 2.65;
      c.beginPath();
      c.arc(cx, H * 0.086, 2.5, 0, math.pi * 2);
      c.arc(cx, H * 0.122, 2.5, 0, math.pi * 2);
      c.fill();
    });
    seg(forceAll || misses > 0, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron", sans-serif';
      c.fillText('MISS', W * 0.72, H * 0.095);
    });
    for (var m = 0; m < 3; m++) {
      seg(forceAll || m < misses, (c) {
        c.beginPath();
        c.arc(W * 0.735 + m * W * 0.068, H * 0.148, mn * 0.024, 0, math.pi * 2);
        c.fill();
      });
    }
    if (mode == Mode.training && trainingHint.isNotEmpty) {
      seg(true, (c) {
        c.font = '900 ${(H * 0.04).floor()}px "Orbitron"';
        c.textAlign = 'center';
        c.fillText(trainingHint, W * 0.5, H * 0.23);
        c.textAlign = 'left';
      });
    }
    seg(true, (c) {
      c.save();
      c.translate(W * 0.42, H * 0.225);
      final s = mn * 0.0028;
      c.scale(s, s);
      c.beginPath();
      c.arc(0, 0, 16, math.pi, 0);
      c.lineTo(14, 10);
      c.lineTo(-14, 10);
      c.fill();
      c.fillRect(-9, -24, 18, 9);
      c.restore();
    });
    for (var l = 0; l < 4; l++) {
      final lx = _laneX(W, l);
      final isToss = forceAll || (octoTossTimer > 0 && octoActiveLane == l);
      seg(isToss, (c) {
        c.lineWidth = math.max(3.0, W * 0.006);
        c.beginPath();
        c.moveTo(W * 0.42 + (l - 1.5) * 14, H * 0.245);
        c.lineTo(lx, H * 0.285);
        c.stroke();
      });
      for (var ys = 0; ys < 4; ys++) {
        Food? f;
        for (final it in foods) {
          if (it.lane == l && it.y == ys) {
            f = it;
            break;
          }
        }
        final act = forceAll || f != null;
        final ck = forceAll || (f != null && f.bounces >= 2);
        final hk = f != null && f.bounces == 1;
        final tp = f != null ? f.type : foodTypes[(l + ys) % 3];
        seg(act, (c) {
          c.save();
          c.translate(lx, [H * 0.34, H * 0.45, H * 0.56, H * 0.67][ys]);
          c.scale(mn * 0.0029, mn * 0.0029);
          c.lineWidth = 3.2;
          if (tp == 'SAUSAGE') {
            c.beginPath();
            c.roundRect(-15, -6, 30, 12, 6);
          } else if (tp == 'EGG') {
            c.beginPath();
            c.arc(0, 0, 12, 0, math.pi * 2);
          } else {
            c.beginPath();
            c.ellipse(-2, 0, 13, 8, 0, 0, math.pi * 2);
            c.moveTo(10, 0);
            c.lineTo(19, -7);
            c.lineTo(19, 7);
          }
          if (!act || ck) {
            c.fill();
          } else {
            c.stroke();
            if (hk) {
              c.beginPath();
              c.arc(0, 0, 5, 0, math.pi * 2);
              c.fill();
            }
          }
          c.restore();
        });
      }
      final cAct = forceAll || (mode != Mode.gameOver && chefLane == l);
      final flp = forceAll || (panFlipTimer > 0 && chefLane == l);
      seg(cAct, (c) {
        c.save();
        c.translate(lx, H * 0.77);
        c.scale(mn * 0.0032, mn * 0.0032);
        c.beginPath();
        c.roundRect(-12, -2, 22, 26, 7);
        c.fill();
        c.beginPath();
        c.arc(-2, -12, 10, 0, math.pi * 2);
        c.fill();
        c.fillRect(-10, -31, 16, 11);
        c.fillRect(flp ? 10 : 14, flp ? -16 : -2, 26, 6);
        c.restore();
      });
    }
    seg(true, (c) {
      c.save();
      c.translate(W * 0.865, H * 0.655);
      c.scale(mn * 0.003, mn * 0.003);
      c.beginPath();
      c.ellipse(0, 0, 24, 6, 0, 0, math.pi * 2);
      c.fill();
      c.restore();
    });
    seg(forceAll || serveTossTimer > 0, (c) {
      c.save();
      c.translate(W * 0.865, H * 0.61);
      c.scale(mn * 0.003, mn * 0.003);
      c.beginPath();
      c.arc(0, 2, 13, math.pi, 0);
      c.fill();
      c.restore();
    });
    final snp = forceAll || dogSnapTimer > 0;
    seg(snp, (c) {
      c.save();
      c.translate(snp && dogSnapLane >= 0 ? _laneX(W, dogSnapLane) : W * 0.85, H * 0.885);
      c.scale(-mn * 0.0028, mn * 0.0028);
      c.beginPath();
      c.roundRect(-14, -4, 26, 14, 6);
      c.fill();
      c.beginPath();
      c.arc(14, -10, 9, 0, math.pi * 2);
      c.fill();
      c.restore();
    });
    if (mode == Mode.gameOver) {
      ctx.save();
      ctx.fillStyle = 'rgba(156,165,139,0.90)';
      ctx.roundRect(W * 0.22, H * 0.42, W * 0.56, H * 0.26, 8);
      ctx.fill();
      ctx.strokeStyle = '#181e15';
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.fillStyle = '#181e15';
      ctx.textAlign = 'center';
      ctx.font = '900 ${(H * 0.072).floor()}px "Orbitron", sans-serif';
      ctx.fillText('GAME OVER', W * 0.5, H * 0.53);
      ctx.font = '700 ${(H * 0.04).floor()}px "Noto Sans TC", sans-serif';
      ctx.fillText('HIGH SCORE: $highScore', W * 0.5, H * 0.62);
      ctx.restore();
    }
  }

  @override
  List<Object?> snapshot() => [
        mode, score, level, misses, chefLane,
        foods.map((f) => [f.lane, f.y, f.dir, f.bounces, f.type]).toList(),
        tickAccumulator, tickCount, spawnCooldown, panFlipTimer, serveTossTimer, octoActiveLane, octoTossTimer,
        dogSnapLane, dogSnapTimer, bonusFlashTimer, levelUpFlashTimer, newRecordFlashTimer, maxFinaleTimer,
        aclFlashTimer, trainingRemainingMs, trainingHint, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'LEFT':
        moveChef(-1);
      case 'RIGHT':
        moveChef(1);
      case 'ACTION': // flip (Space / Z / ArrowUp)
        idle ? startGame(lastPlayMode) : triggerFlipAction();
      case 'ACTION2': // serve (X / Enter)
        idle ? startGame(lastPlayMode) : triggerServeAction();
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
