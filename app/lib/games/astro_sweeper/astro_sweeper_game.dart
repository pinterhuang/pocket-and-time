// Dart port of astro-sweeper-gw.html (AstroSweeperGame).
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const astroPalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');
const itemTypes = ['BOLT', 'BATTERY', 'METEOR'];

class Item {
  Item(this.lane, this.y, this.type);
  int lane, y;
  String type;
}

class AstroSound extends PiezoEngine {
  AstroSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 660 : 550, 0.025, 'square', 0.04);
  void playMove() => playTone(1240, 0.028, 'square', 0.055);
  void playMagnet() {
    playTone(1480, 0.045, 'square', 0.075, 0);
    playTone(1960, 0.055, 'square', 0.075, 0.045);
  }

  void playCollect(int cnt) {
    final b = 1100.0 + cnt * 140;
    playTone(b, 0.045, 'square', 0.09, 0);
    playTone(b * 1.25, 0.06, 'square', 0.09, 0.045);
  }

  void playRecycle() => seq([1046, 1318, 1568, 2093], (_) => 0.055, 0.09, 0.05);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(280, 0.12, 'sawtooth', 0.11, 0);
    playTone(170, 0.25, 'sawtooth', 0.12, 0.14);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class AstroSweeperGame implements GameCore {
  AstroSweeperGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
  });

  final AstroSound sound;
  final HostEvents host;
  final RandomFn random;
  final DateTime Function() clock;
  final void Function(int)? onSaveHighScore;
  final void Function()? onUiChanged;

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
  int station = 2;
  int bag = 0;
  double magnetTimer = 0, recycleFlashTimer = 0;
  List<Item> items = [];
  double bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0, spawnCooldown = 0;
  double? _lastFrameTime;
  double demoTimer = 0, _runStartMs = 0, _now = 0;

  void _ui() => onUiChanged?.call();

  @override
  int get screens => 1;
  @override
  bool get muted => sound.muted;

  bool get _active => mode == Mode.gameA || mode == Mode.gameB || mode == Mode.training;

  void startGame(String m) {
    sound.init();
    mode = m;
    if (m != Mode.training) lastPlayMode = m;
    score = 0;
    level = 1;
    newRecordBrokenThisRun = false;
    misses = 0;
    station = 2;
    bag = 0;
    items = m == Mode.training ? [Item(2, 1, 'BATTERY')] : [];
    tickAccumulator = 0;
    tickCount = 0;
    spawnCooldown = 0;
    _runStartMs = _now;
    _ui();
    sound.playStart();
    host.haptic('medium');
  }

  void enterTimeMode() {
    sound.init();
    mode = Mode.time;
    misses = 0;
    station = 2;
    bag = 2;
    items = [Item(1, 1, 'BOLT'), Item(3, 2, 'BATTERY')];
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    bag = 0;
    items = [];
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  void moveAstro(int d) {
    if (!_active) return;
    host.haptic('light');
    final n = math.max(0, math.min(4, station + d));
    if (n != station) {
      station = n;
      sound.playMove();
      checkStationLanding();
    }
  }

  void triggerMagnet() {
    if (!_active) return;
    magnetTimer = 240;
    if (station == 0) {
      if (bag > 0) {
        final bonus = bag == 4 ? 40 : 0;
        final gained = bag * 25 + bonus;
        bag = 0;
        recycleFlashTimer = 550;
        host.haptic('success');
        addScore(gained);
        sound.playRecycle();
      } else {
        sound.playMagnet();
      }
      return;
    }
    var pulled = false;
    for (var i = items.length - 1; i >= 0; i--) {
      final it = items[i];
      if (it.lane == station && it.type != 'METEOR' && (it.y == 2 || it.y == 3)) {
        if (bag < 4) {
          items.removeAt(i);
          bag++;
          host.haptic('medium');
          addScore(it.type == 'BATTERY' ? 30 : 20, {'magnet_pull': true});
          sound.playCollect(bag);
          pulled = true;
        }
      }
    }
    if (!pulled) sound.playMagnet();
  }

  void checkStationLanding() {
    for (var i = items.length - 1; i >= 0; i--) {
      final it = items[i];
      if (it.lane == station && it.y == 3) {
        if (it.type == 'METEOR') {
          items.removeAt(i);
          handleMiss();
          return;
        } else if (bag < 4) {
          items.removeAt(i);
          bag++;
          addScore(it.type == 'BATTERY' ? 15 : 10);
          sound.playCollect(bag);
        }
      }
    }
  }

  void addScore(int pts, [Map<String, Object?> flags = const {}]) {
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

  void handleMiss() {
    if (mode == Mode.training) return;
    misses++;
    bag = 0;
    sound.playMiss();
    host.haptic('error');
    if (misses >= 3) {
      mode = Mode.gameOver;
      _ui();
      sound.playGameOver();
      host.gameOver(score, (_now - _runStartMs).round(), lastPlayMode);
    }
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    for (var i = items.length - 1; i >= 0; i--) {
      if (i >= items.length) continue;
      final it = items[i];
      it.y++;
      if (it.y == 3 && it.lane == station) {
        if (it.type == 'METEOR') {
          items.removeAt(i);
          handleMiss();
          if (mode == Mode.gameOver) return;
          continue;
        } else if (bag < 4) {
          items.removeAt(i);
          bag++;
          addScore(it.type == 'BATTERY' ? 15 : 10);
          sound.playCollect(bag);
          continue;
        }
      }
      if (it.y >= 4) {
        final tp = it.type;
        items.removeAt(i);
        if (tp != 'METEOR') {
          handleMiss();
          if (mode == Mode.gameOver) return;
        }
      }
    }
    if (spawnCooldown > 0) {
      spawnCooldown--;
    } else {
      final maxItems = mode == Mode.gameB ? math.min(5, 2 + score ~/ 110) : math.min(3, 1 + score ~/ 100);
      if (items.length < maxItems) {
        final targetTick = tickCount + 3;
        final landingConflict = items.any((it) {
          final rem = 3 - it.y;
          return rem >= 0 && (targetTick - (tickCount + rem)).abs() <= 1;
        });
        final activeMeteorsAtTarget = items.where((it) => it.type == 'METEOR' && (3 - it.y) == 3).length;
        final freeLanes = landingConflict ? <int>[] : [1, 2, 3, 4].where((l) => !items.any((it) => it.lane == l && it.y <= 1)).toList();
        if (freeLanes.isNotEmpty) {
          final cl = freeLanes[(random() * freeLanes.length).floor()];
          var tp = itemTypes[(random() * itemTypes.length).floor()];
          if (tp == 'METEOR' && activeMeteorsAtTarget >= 2) tp = 'BOLT';
          items.add(Item(cl, 0, tp));
          spawnCooldown = (mode == Mode.gameB ? 1 : 2) + (random() < 0.35 ? 1 : 0);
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
    magnetTimer = dec(magnetTimer);
    recycleFlashTimer = dec(recycleFlashTimer);
    bonusFlashTimer = dec(bonusFlashTimer);
    levelUpFlashTimer = dec(levelUpFlashTimer);
    newRecordFlashTimer = dec(newRecordFlashTimer);
    maxFinaleTimer = dec(maxFinaleTimer);
    if (_active) {
      tickAccumulator += dt;
      final startMs = mode == Mode.gameB ? 560 : 700;
      final floorMs = mode == Mode.gameB ? 165 : 190;
      final p = math.min(1.0, score / 1600);
      final eased = p * p * (3 - 2 * p);
      final interval = mode == Mode.training ? 650 : (startMs - (startMs - floorMs) * eased).round();
      if (tickAccumulator >= interval) {
        tickAccumulator -= interval;
        advanceGameTick();
        if (mode == Mode.training) {
          Item? target;
          for (final it in items) {
            if (it.type != 'METEOR') {
              target = it;
              break;
            }
          }
          if (bag >= 3) {
            if (station > 0) {
              moveAstro(-1);
            } else {
              triggerMagnet();
            }
          } else if (target != null) {
            if (station != target.lane) {
              moveAstro(target.lane > station ? 1 : -1);
            } else if (target.y >= 2) {
              triggerMagnet();
            }
          }
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 720) {
        demoTimer = 0;
        for (final it in items) {
          it.y = (it.y + 1) % 4;
          if (it.y == 3) {
            station = it.lane;
            magnetTimer = 220;
          }
        }
      }
    }
  }

  double _stationX(double W, int st) => W * 0.14 + st * W * 0.185;

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, astroPalette);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.40)';
    ctx.lineWidth = math.max(2.0, W * 0.0038);
    ctx.beginPath();
    ctx.moveTo(W * 0.04, H * 0.91);
    ctx.quadraticCurveTo(W * 0.5, H * 0.86, W * 0.96, H * 0.91);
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
    seg(forceAll || mode == Mode.gameA || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.042).floor()}px "Orbitron", sans-serif';
      c.fillText('LV.$level', W * 0.22, H * 0.147);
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
          ctx, W * 0.39 + i * (W * 0.04 * 1.32) + (i >= 2 ? W * 0.01 : 0), H * 0.055, W * 0.04, H * 0.098, disp[i], astroPalette);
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
    final banner = maxFinaleTimer > 0
        ? '* 9999 MAX! *'
        : (newRecordFlashTimer > 0
            ? '* NEW RECORD *'
            : (levelUpFlashTimer > 0 ? '^ LEVEL $level! ^' : (recycleFlashTimer > 0 ? '* RECYCLED! *' : '')));
    seg(forceAll || banner != '', (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron", sans-serif';
      c.fillText(banner.isNotEmpty ? banner : '* NEW RECORD *', W * 0.64, H * 0.23);
    });
    seg(true, (c) {
      final rx = _stationX(W, 0), ry = H * 0.68, s = mn * 0.0032;
      c.save();
      c.translate(rx, ry);
      c.scale(s, s);
      c.beginPath();
      c.moveTo(-16, 24);
      c.lineTo(-12, -12);
      c.lineTo(12, -12);
      c.lineTo(16, 24);
      c.closePath();
      c.fill();
      c.fillRect(-15, -18, 30, 5);
      c.restore();
    });
    for (var l = 1; l <= 4; l++) {
      final lx = _stationX(W, l);
      for (var ys = 0; ys < 4; ys++) {
        Item? it;
        for (final x in items) {
          if (x.lane == l && x.y == ys) {
            it = x;
            break;
          }
        }
        final act = forceAll || it != null;
        final tp = it != null ? it.type : itemTypes[(l + ys) % 3];
        seg(act, (c) {
          c.save();
          c.translate(lx, [H * 0.28, H * 0.41, H * 0.54, H * 0.67][ys]);
          c.scale(mn * 0.0029, mn * 0.0029);
          if (tp == 'BOLT') {
            c.fillRect(-10, -8, 20, 6);
            c.fillRect(-4, -2, 8, 14);
          } else if (tp == 'BATTERY') {
            c.beginPath();
            c.roundRect(-8, -10, 16, 22, 3);
            c.fill();
            c.fillRect(-4, -14, 8, 4);
          } else {
            c.beginPath();
            c.arc(0, 3, 11, 0, math.pi * 2);
            c.fill();
            c.beginPath();
            c.moveTo(-10, -2);
            c.lineTo(0, -18);
            c.lineTo(10, -2);
            c.fill();
          }
          c.restore();
        });
      }
    }
    for (var st = 0; st < 5; st++) {
      final act = forceAll || (mode != Mode.gameOver && station == st);
      final mag = forceAll || (magnetTimer > 0 && station == st);
      final sx = _stationX(W, st), sy = H * 0.79;
      seg(act, (c) {
        c.save();
        c.translate(sx, sy);
        final s = mn * 0.0031;
        c.scale(s, s);
        c.beginPath();
        c.roundRect(-10, -4, 20, 22, 6);
        c.fill();
        c.beginPath();
        c.arc(0, -14, 10, 0, math.pi * 2);
        c.fill();
        c.fillStyle = '#97a086';
        c.beginPath();
        c.roundRect(-6, -17, 12, 7, 3);
        c.fill();
        c.restore();
        if (act && bag > 0) {
          for (var b = 0; b < bag; b++) {
            c.beginPath();
            c.arc(sx - 12 + b * 8, sy - H * 0.095, 2.5, 0, math.pi * 2);
            c.fill();
          }
        }
      });
      seg(mag, (c) {
        c.save();
        c.translate(sx, sy - H * 0.08);
        c.lineWidth = 2.5;
        c.beginPath();
        c.arc(0, 0, 12, math.pi * 1.15, math.pi * 1.85);
        c.stroke();
        c.beginPath();
        c.arc(0, 0, 19, math.pi * 1.15, math.pi * 1.85);
        c.stroke();
        c.restore();
      });
    }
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
        mode, score, level, misses, station, bag, magnetTimer, recycleFlashTimer,
        items.map((i) => [i.lane, i.y, i.type]).toList(), bonusFlashTimer, levelUpFlashTimer, newRecordFlashTimer,
        maxFinaleTimer, aclFlashTimer, tickAccumulator, tickCount, spawnCooldown, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'LEFT':
        moveAstro(-1);
      case 'RIGHT':
        moveAstro(1);
      case 'ACTION':
        idle ? startGame(lastPlayMode) : triggerMagnet();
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
