// Dart port of phantom-maze-gw.html (PhantomMazeGame): two LCD screens.
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const mazePalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');

class Ghost {
  Ghost(this.floor, this.x, this.dir, this.stunnedTicks);
  int floor, x, dir, stunnedTicks;
}

class MazeSound extends PiezoEngine {
  MazeSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 520 : 440, 0.025, 'square', 0.038);
  void playStep() => playTone(920, 0.028, 'square', 0.055);
  void playKey() => seq([1318, 1760], (_) => 0.05, 0.09, 0.045);
  void playTrap() {
    playTone(320, 0.06, 'square', 0.09, 0);
    playTone(180, 0.08, 'square', 0.1, 0.05);
  }

  void playChest() => seq([1046, 1318, 1568, 2093, 2637], (_) => 0.06, 0.095, 0.055);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(250, 0.12, 'sawtooth', 0.11, 0);
    playTone(155, 0.25, 'sawtooth', 0.12, 0.13);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class PhantomMazeGame implements GameCore {
  PhantomMazeGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
  });

  final MazeSound sound;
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
  int playerFloor = 0, playerX = 0, facing = 1;
  List<bool> keys = [true, true, true];
  List<Ghost> ghosts = [];
  double gateTimer = 0;
  int trapCooldownTicks = 0;
  double chestFlashTimer = 0, bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0;
  double? _lastFrameTime;
  double demoTimer = 0, _runStartMs = 0, _now = 0;

  void _ui() => onUiChanged?.call();

  @override
  int get screens => 2;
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
    playerFloor = 0;
    playerX = 0;
    facing = 1;
    keys = [true, true, true];
    ghosts = [Ghost(0, 3, -1, 0), Ghost(1, 2, -1, 0)];
    if (m == Mode.gameB) ghosts.add(Ghost(1, 0, 1, 0));
    gateTimer = 0;
    trapCooldownTicks = 0;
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
    playerFloor = 0;
    playerX = 1;
    keys = [true, false, true];
    ghosts = [Ghost(0, 3, -1, 0), Ghost(1, 1, 1, 0)];
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  void moveExplorer(int dx, int dy) {
    if (!_active) return;
    if (dx != 0) {
      final nx = math.max(0, math.min(3, playerX + dx));
      if (nx != playerX) {
        host.haptic('light');
        playerX = nx;
        facing = dx;
        sound.playStep();
      }
    } else if (dy != 0) {
      if (playerX == 0 || playerX == 1 || playerX == 3) {
        final nf = dy < 0 ? 0 : 1;
        if (nf != playerFloor) {
          host.haptic('light');
          playerFloor = nf;
          sound.playStep();
        }
      }
    }
    checkRoomInteractions();
  }

  void triggerTrap() {
    if (!_active) return;
    if (trapCooldownTicks > 0) {
      sound.playStep();
      return;
    }
    trapCooldownTicks = 6;
    gateTimer = 520;
    var sealedCount = 0;
    for (final g in ghosts) {
      if (g.stunnedTicks <= 0 && g.floor == playerFloor && (g.x == 1 || g.x == 2)) {
        g.stunnedTicks = 6;
        sealedCount++;
      }
    }
    sound.playTrap();
    if (sealedCount > 0) {
      host.haptic('success');
      addScore(50 * sealedCount, {'seal_ghost': true});
    }
  }

  void checkRoomInteractions() {
    if (playerFloor == 0 && playerX == 3 && keys[0]) {
      keys[0] = false;
      addScore(25);
      sound.playKey();
    }
    if (playerFloor == 1 && playerX == 0 && keys[1]) {
      keys[1] = false;
      addScore(25);
      sound.playKey();
    }
    if (playerFloor == 1 && playerX == 3 && keys[2]) {
      keys[2] = false;
      addScore(25);
      sound.playKey();
    }
    if (playerFloor == 0 && playerX == 2 && keys.every((k) => !k)) {
      keys = [true, true, true];
      chestFlashTimer = 850;
      host.haptic('success');
      addScore(100, {'chest': true});
      sound.playChest();
    }
    final hit = ghosts.any((g) => g.stunnedTicks <= 0 && g.floor == playerFloor && g.x == playerX);
    if (hit) handleMiss();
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

  int getBalancedTickInterval() {
    if (mode == Mode.training) return 680;
    final startMs = mode == Mode.gameB ? 620 : 780;
    final floorMs = mode == Mode.gameB ? 210 : 250;
    final p = math.min(1.0, score / 1600);
    final eased = p * p * (3 - 2 * p);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    if (trapCooldownTicks > 0) trapCooldownTicks--;
    for (var idx = 0; idx < ghosts.length; idx++) {
      final g = ghosts[idx];
      if (g.stunnedTicks > 0) {
        g.stunnedTicks--;
        continue;
      }
      if ((g.x == 0 || g.x == 1 || g.x == 3) && g.floor != playerFloor && (tickCount + idx) % 3 == 0) {
        g.floor = playerFloor;
      } else {
        g.x += g.dir;
        if (g.x >= 3) {
          g.x = 3;
          g.dir = -1;
        } else if (g.x <= 0) {
          g.x = 0;
          g.dir = 1;
        }
      }
    }
    final hit = ghosts.any((g) => g.stunnedTicks <= 0 && g.floor == playerFloor && g.x == playerX);
    if (hit) handleMiss();
  }

  void handleMiss() {
    if (mode == Mode.training) return;
    misses++;
    sound.playMiss();
    host.haptic('error');
    playerFloor = 0;
    playerX = 0;
    if (misses >= 3) {
      mode = Mode.gameOver;
      _ui();
      sound.playGameOver();
      host.gameOver(score, (_now - _runStartMs).round(), lastPlayMode);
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
    gateTimer = dec(gateTimer);
    chestFlashTimer = dec(chestFlashTimer);
    bonusFlashTimer = dec(bonusFlashTimer);
    levelUpFlashTimer = dec(levelUpFlashTimer);
    newRecordFlashTimer = dec(newRecordFlashTimer);
    maxFinaleTimer = dec(maxFinaleTimer);
    if (_active) {
      tickAccumulator += dt;
      final interval = getBalancedTickInterval();
      if (tickAccumulator >= interval) {
        tickAccumulator -= interval;
        advanceGameTick();
        if (mode == Mode.training) {
          final inCenter = ghosts.any((g) => g.stunnedTicks <= 0 && g.floor == playerFloor && (g.x == 1 || g.x == 2));
          if (inCenter) {
            triggerTrap();
          } else if (keys[0]) {
            if (playerFloor != 0) {
              moveExplorer(0, -1);
            } else if (playerX != 3) {
              moveExplorer(1, 0);
            }
          } else if (keys[1]) {
            if (playerFloor != 1) {
              moveExplorer(0, 1);
            } else if (playerX != 0) {
              moveExplorer(-1, 0);
            }
          } else if (keys[2]) {
            if (playerFloor != 1) {
              moveExplorer(0, 1);
            } else if (playerX != 3) {
              moveExplorer(1, 0);
            }
          } else {
            if (playerFloor != 0) {
              moveExplorer(0, -1);
            } else if (playerX != 2) {
              moveExplorer(playerX < 2 ? 1 : -1, 0);
            }
          }
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 720) {
        demoTimer = 0;
        for (final g in ghosts) {
          g.x += g.dir;
          if (g.x >= 3 || g.x <= 0) g.dir *= -1;
        }
      }
    }
  }

  void _explorer(Ctx2D ctx, double x, double y, double scale, int facing) {
    ctx.save();
    ctx.translate(x, y);
    if (facing < 0) ctx.scale(-1, 1);
    ctx.scale(scale, scale);
    ctx.fillRect(-10, -24, 20, 3);
    ctx.beginPath();
    ctx.arc(0, -24, 6, math.pi, 0);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(0, -16, 5.5, 0, math.pi * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(-8, -9);
    ctx.lineTo(7, -9);
    ctx.lineTo(10, 12);
    ctx.lineTo(-10, 12);
    ctx.closePath();
    ctx.fill();
    ctx.fillRect(8, -6, 8, 3);
    ctx.beginPath();
    ctx.roundRect(13, -3, 6, 9, 2);
    ctx.fill();
    ctx.restore();
  }

  void _phantom(Ctx2D ctx, double x, double y, double scale, bool isStunned) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);
    ctx.beginPath();
    ctx.arc(0, -12, 11, math.pi, 0);
    ctx.lineTo(11, 10);
    ctx.lineTo(5.5, 4);
    ctx.lineTo(0, 10);
    ctx.lineTo(-5.5, 4);
    ctx.lineTo(-11, 10);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = '#97a086';
    ctx.beginPath();
    ctx.arc(-4, -12, 2.5, 0, math.pi * 2);
    ctx.arc(4, -12, 2.5, 0, math.pi * 2);
    ctx.fill();
    if (isStunned) {
      ctx.fillStyle = '#181e15';
      ctx.fillRect(-13, -26, 26, 3);
      ctx.fillRect(-8, -30, 16, 2.5);
    }
    ctx.restore();
  }

  void _key(Ctx2D ctx, double x, double y, double scale) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.arc(-7, 0, 5.5, 0, math.pi * 2);
    ctx.stroke();
    ctx.fillRect(-1, -1.8, 15, 3.6);
    ctx.fillRect(7, 1.8, 3, 5);
    ctx.fillRect(11, 1.8, 3, 5);
    ctx.restore();
  }

  void _floorRooms(Ctx2D ctx, double W, double H, int floorIdx, bool forceAll) {
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, mazePalette);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.4)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(W * 0.05, H * 0.86);
    ctx.lineTo(W * 0.95, H * 0.86);
    ctx.stroke();
    for (final col in [0, 1, 3]) {
      final sx = W * (0.14 + col * 0.24);
      ctx.beginPath();
      for (var s = 0; s < 4; s++) {
        ctx.moveTo(sx - 13, H * (0.46 + s * 0.1));
        ctx.lineTo(sx + 13, H * (0.46 + s * 0.1));
      }
      ctx.stroke();
    }
    ctx.restore();
    final sc = math.min(W / 760, H / 240) * 0.92;
    for (final col in [0, 1, 2, 3]) {
      final rx = W * (0.14 + col * 0.24), ry = H * 0.68;
      if (col == 1 || col == 2) {
        final gateDown = forceAll ||
            gateTimer > 0 ||
            ghosts.any((g) => g.stunnedTicks > 0 && g.floor == floorIdx && (g.x == 1 || g.x == 2));
        seg(gateDown, (c) {
          c.fillRect(rx - 13, H * 0.36, 3.5, H * 0.48);
          c.fillRect(rx - 4, H * 0.36, 3.5, H * 0.48);
          c.fillRect(rx + 5, H * 0.36, 3.5, H * 0.48);
          c.fillRect(rx + 12, H * 0.36, 3.5, H * 0.48);
          c.fillRect(rx - 14, H * 0.48, 30, 3.5);
          c.fillRect(rx - 14, H * 0.64, 30, 3.5);
        });
      }
      final hasExplorer = forceAll || (mode != Mode.gameOver && playerFloor == floorIdx && playerX == col);
      seg(hasExplorer, (c) => _explorer(c, rx, ry, sc, facing));
      Ghost? ghost;
      for (final g in ghosts) {
        if (g.floor == floorIdx && g.x == col) {
          ghost = g;
          break;
        }
      }
      seg(forceAll || ghost != null, (c) => _phantom(c, rx, ry, sc, ghost != null && ghost.stunnedTicks > 0));
    }
  }

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) => screen == 0 ? _top(ctx, W, H) : _bottom(ctx, W, H);

  void _top(Ctx2D ctx, double W, double H) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, mazePalette);
    ctx.clearRect(0, 0, W, H);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    final labelY = H * 0.15;
    seg(forceAll || mode == Mode.gameA, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron"';
      c.fillText('GAME A', W * 0.04, labelY);
    });
    seg(forceAll || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron"';
      c.fillText('GAME B', W * 0.04, labelY + H * 0.09);
    });
    seg(forceAll || mode == Mode.time, (c) {
      c.font = '900 ${(H * 0.072).floor()}px "Orbitron"';
      c.fillText('TIME', W * 0.22, labelY);
    });
    seg(forceAll || mode == Mode.gameA || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.072).floor()}px "Orbitron"';
      c.fillText('LV.$level', W * 0.22, labelY + H * 0.09);
    });
    var str = score.toString().padLeft(4, ' ');
    var colon = false;
    if (mode == Mode.time && !forceAll) {
      final n = clock();
      str = '${n.hour.toString().padLeft(2, '0')}${n.minute.toString().padLeft(2, '0')}';
      colon = n.second % 2 == 0;
    } else if (forceAll) {
      str = '8888';
      colon = true;
    }
    final dW = W * 0.038, dH = H * 0.165, sX = W * 0.39, sY = H * 0.075;
    for (var i = 0; i < 4; i++) {
      drawSevenSegmentDigit(ctx, sX + i * (dW * 1.32) + (i >= 2 ? dW * 0.24 : 0), sY, dW, dH, str[i], mazePalette, 2);
    }
    seg(colon, (c) {
      final cx = sX + dW * 2.65;
      c.beginPath();
      c.arc(cx, sY + dH * 0.32, dW * 0.11, 0, math.pi * 2);
      c.arc(cx, sY + dH * 0.68, dW * 0.11, 0, math.pi * 2);
      c.fill();
    });
    seg(forceAll || misses > 0, (c) {
      c.font = '900 ${(H * 0.075).floor()}px "Orbitron"';
      c.fillText('MISS', W * 0.72, labelY);
    });
    for (var m = 0; m < 3; m++) {
      seg(forceAll || m < misses, (c) {
        c.beginPath();
        c.arc(W * 0.735 + m * W * 0.068, H * 0.22, mn * 0.042, 0, math.pi * 2);
        c.fill();
      });
    }
    seg(true, (c) {
      c.beginPath();
      c.roundRect(W * 0.58, H * 0.66, 30, 18, 3);
      c.fill();
      c.fillStyle = '#97a086';
      c.fillRect(W * 0.58, H * 0.71, 30, 2.5);
      c.beginPath();
      c.arc(W * 0.58 + 15, H * 0.72, 2.8, 0, math.pi * 2);
      c.fill();
    });
    final sc = math.min(W / 760, H / 240) * 0.92;
    seg(forceAll || keys[0], (c) => _key(c, W * 0.87, H * 0.68, sc));
    _floorRooms(ctx, W, H, 0, forceAll);
  }

  void _bottom(Ctx2D ctx, double W, double H) {
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, mazePalette);
    ctx.clearRect(0, 0, W, H);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    final sc = math.min(W / 760, H / 240) * 0.92;
    seg(forceAll || keys[1], (c) => _key(c, W * 0.14, H * 0.68, sc));
    seg(forceAll || keys[2], (c) => _key(c, W * 0.87, H * 0.68, sc));
    _floorRooms(ctx, W, H, 1, forceAll);
    if (mode == Mode.gameOver) {
      ctx.save();
      ctx.fillStyle = 'rgba(156,165,139,0.9)';
      ctx.roundRect(W * 0.22, H * 0.30, W * 0.56, H * 0.38, 8);
      ctx.fill();
      ctx.strokeStyle = '#181e15';
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.fillStyle = '#181e15';
      ctx.textAlign = 'center';
      ctx.font = '900 ${(H * 0.11).floor()}px "Orbitron"';
      ctx.fillText('GAME OVER', W * 0.5, H * 0.48);
      ctx.font = '700 ${(H * 0.062).floor()}px "Noto Sans TC"';
      ctx.fillText('HIGH SCORE: $highScore', W * 0.5, H * 0.61);
      ctx.restore();
    }
  }

  @override
  List<Object?> snapshot() => [
        mode, score, level, misses, playerFloor, playerX, facing, keys.map((k) => k ? 1 : 0).toList(),
        ghosts.map((g) => [g.floor, g.x, g.dir, g.stunnedTicks]).toList(), gateTimer, trapCooldownTicks,
        chestFlashTimer, bonusFlashTimer, levelUpFlashTimer, newRecordFlashTimer, maxFinaleTimer, aclFlashTimer,
        tickAccumulator, tickCount, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'UP':
        moveExplorer(0, -1);
      case 'DOWN':
        moveExplorer(0, 1);
      case 'LEFT':
        moveExplorer(-1, 0);
      case 'RIGHT':
        moveExplorer(1, 0);
      case 'ACTION':
        idle ? startGame(lastPlayMode) : triggerTrap();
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
