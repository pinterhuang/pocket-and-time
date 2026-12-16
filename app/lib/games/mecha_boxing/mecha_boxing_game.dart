// Dart port of mecha-boxing-gw.html (MechaBoxingGame).
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const boxingPalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');

class BoxingSound extends PiezoEngine {
  BoxingSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 620 : 520, 0.025, 'square', 0.038);
  void playDodge() => playTone(1180, 0.03, 'square', 0.06);
  void playBlock() => playTone(420, 0.055, 'square', 0.08);
  void playJab() {
    playTone(980, 0.04, 'square', 0.085, 0);
    playTone(1380, 0.045, 'square', 0.085, 0.03);
  }

  void playUppercut() => seq([784, 1046, 1318, 1760, 2349], (_) => 0.05, 0.1, 0.035);
  void playKO() => seq([1046, 1318, 1568, 2093, 2637, 2093, 2637], (_) => 0.065, 0.1, 0.06);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(230, 0.13, 'sawtooth', 0.12, 0);
    playTone(140, 0.26, 'sawtooth', 0.13, 0.14);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class MechaBoxingGame implements GameCore {
  MechaBoxingGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
  });

  final BoxingSound sound;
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
  int level = 1, round = 1;
  bool newRecordBrokenThisRun = false;
  int misses = 0;
  String playerStance = 'CENTER';
  int playerEnergy = 0;
  int jabSide = 0;
  double jabTimer = 0, upperTimer = 0, punchCooldownMs = 0;
  int bossHp = 6, bossMaxHp = 6;
  String bossState = 'IDLE';
  int bossStateTicks = 0, idleHitsTaken = 0;
  double koFlashTimer = 0, bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0;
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
    round = 1;
    newRecordBrokenThisRun = false;
    misses = 0;
    playerStance = 'CENTER';
    playerEnergy = 0;
    bossMaxHp = 6;
    bossHp = 6;
    bossState = 'IDLE';
    bossStateTicks = 2;
    idleHitsTaken = 0;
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
    bossHp = 6;
    bossState = 'IDLE';
    playerStance = 'CENTER';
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

  void setStance(String s) {
    if (!_active) return;
    host.haptic('light');
    playerStance = s;
    sound.playDodge();
  }

  void throwJab() {
    if (!_active) return;
    if (punchCooldownMs > 0 && mode != Mode.training) return;
    punchCooldownMs = 260;
    if (playerStance != 'CENTER') playerStance = 'CENTER';
    jabSide = (jabSide + 1) % 2;
    jabTimer = 180;
    if (bossState == 'WINDUP_L' || bossState == 'WINDUP_R' || bossState == 'WINDUP_BEAM' || bossState == 'KNOCKDOWN') {
      sound.playBlock();
      return;
    }
    if (bossState == 'IDLE') {
      if (idleHitsTaken >= 2) {
        sound.playBlock();
        bossState = random() < 0.5 ? 'WINDUP_L' : 'WINDUP_R';
        bossStateTicks = 1;
        return;
      }
      idleHitsTaken++;
    }
    final isCounter = bossState == 'STUNNED';
    playerEnergy = math.min(4, playerEnergy + 1);
    bossHp = math.max(0, bossHp - 1);
    addScore(isCounter ? 20 : 10);
    sound.playJab();
    if (bossHp == 0) triggerBossKnockdown();
  }

  void throwUppercut() {
    if (!_active) return;
    if (playerEnergy < 4) {
      sound.playBlock();
      return;
    }
    if (playerStance != 'CENTER') playerStance = 'CENTER';
    playerEnergy = 0;
    upperTimer = 340;
    if (bossState == 'KNOCKDOWN') {
      sound.playBlock();
      return;
    }
    bossHp = math.max(0, bossHp - 3);
    host.haptic('heavy');
    addScore(60, {'uppercut': true});
    sound.playUppercut();
    if (bossHp == 0) {
      triggerBossKnockdown();
    } else {
      bossState = 'IDLE';
      bossStateTicks = 1;
      idleHitsTaken = 2;
    }
  }

  void triggerBossKnockdown() {
    bossState = 'KNOCKDOWN';
    bossStateTicks = 3;
    koFlashTimer = 900;
    host.haptic('success');
    addScore(100, {'ko': true});
    sound.playKO();
  }

  void addScore(int pts, [Map<String, Object?> flags = const {}]) {
    final clearStep = score >= 1000 ? 500 : 300;
    final prev = score;
    final pH = prev ~/ clearStep;
    final pLv = math.min(9, 1 + prev ~/ 180);
    score = math.min(9999, score + pts);
    final nH = score ~/ clearStep;
    final nLv = math.min(9, 1 + score ~/ 180);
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
    final floorMs = mode == Mode.gameB ? 205 : 240;
    final p = math.min(1.0, score / 1600);
    final eased = p * p * (3 - 2 * p);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    if (bossStateTicks > 0) {
      bossStateTicks--;
      if (bossStateTicks > 0) return;
    }
    if (bossState == 'KNOCKDOWN') {
      round++;
      bossMaxHp = math.min(12, 5 + round);
      bossHp = bossMaxHp;
      bossState = 'IDLE';
      bossStateTicks = 2;
      idleHitsTaken = 0;
    } else if (bossState == 'STUNNED') {
      bossState = 'IDLE';
      bossStateTicks = 1;
    } else if (bossState == 'IDLE') {
      idleHitsTaken = 0;
      final attacks = mode == Mode.gameB ? ['WINDUP_L', 'WINDUP_R', 'WINDUP_BEAM'] : ['WINDUP_L', 'WINDUP_R'];
      bossState = attacks[(random() * attacks.length).floor()];
      bossStateTicks = (mode == Mode.gameB && round >= 3) ? 1 : 2;
    } else if (bossState == 'WINDUP_L') {
      bossState = 'STRIKE_L';
      bossStateTicks = 1;
      if (playerStance != 'RIGHT') handleMiss();
    } else if (bossState == 'WINDUP_R') {
      bossState = 'STRIKE_R';
      bossStateTicks = 1;
      if (playerStance != 'LEFT') handleMiss();
    } else if (bossState == 'WINDUP_BEAM') {
      bossState = 'STRIKE_BEAM';
      bossStateTicks = 1;
      if (playerStance != 'GUARD') handleMiss();
    } else if (bossState == 'STRIKE_L' || bossState == 'STRIKE_R') {
      bossState = 'STUNNED';
      bossStateTicks = 2;
      playerStance = 'CENTER';
    } else if (bossState == 'STRIKE_BEAM') {
      bossState = 'IDLE';
      bossStateTicks = 2;
      playerStance = 'CENTER';
    }
  }

  void handleMiss() {
    if (mode == Mode.training) return;
    misses++;
    sound.playMiss();
    host.haptic('error');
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
    jabTimer = dec(jabTimer);
    upperTimer = dec(upperTimer);
    punchCooldownMs = dec(punchCooldownMs);
    koFlashTimer = dec(koFlashTimer);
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
          if (bossState == 'WINDUP_L') {
            setStance('RIGHT');
          } else if (bossState == 'WINDUP_R') {
            setStance('LEFT');
          } else if (bossState == 'WINDUP_BEAM') {
            setStance('GUARD');
          } else if (bossState == 'STUNNED' || bossState == 'IDLE') {
            playerEnergy >= 4 ? throwUppercut() : throwJab();
          }
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 700) {
        demoTimer = 0;
        jabSide = (jabSide + 1) % 2;
        jabTimer = 220;
      }
    }
  }

  void _boss(Ctx2D ctx, double bx, double by, double scale) {
    ctx.save();
    ctx.translate(bx, by);
    ctx.scale(scale, scale);
    ctx.fillRect(-16, -54, 4, 14);
    ctx.fillRect(12, -54, 4, 14);
    ctx.beginPath();
    ctx.roundRect(-24, -42, 48, 28, 6);
    ctx.fill();
    ctx.fillStyle = '#97a086';
    ctx.fillRect(-16, -34, 32, 9);
    ctx.fillStyle = '#181e15';
    ctx.fillRect(-12, -32, 8, 5);
    ctx.fillRect(4, -32, 8, 5);
    ctx.beginPath();
    ctx.moveTo(-44, -10);
    ctx.lineTo(44, -10);
    ctx.lineTo(34, 24);
    ctx.lineTo(-34, 24);
    ctx.closePath();
    ctx.fill();
    ctx.beginPath();
    ctx.roundRect(-30, 27, 60, 10, 5);
    ctx.fill();
    ctx.restore();
  }

  void _fist(Ctx2D ctx, double fx, double fy, double r, double scale) {
    ctx.save();
    ctx.translate(fx, fy);
    ctx.scale(scale, scale);
    ctx.beginPath();
    ctx.roundRect(-r, -r * 0.85, r * 2, r * 1.7, r * 0.5);
    ctx.fill();
    ctx.fillStyle = '#97a086';
    ctx.fillRect(-r * 0.65, -r * 0.2, r * 1.3, 3);
    ctx.restore();
  }

  void _glove(Ctx2D ctx, double gx, double gy, double scale, bool isLeft) {
    ctx.save();
    ctx.translate(gx, gy);
    if (!isLeft) ctx.scale(-1, 1);
    ctx.scale(scale, scale);
    ctx.beginPath();
    ctx.roundRect(-18, -16, 36, 26, 11);
    ctx.fill();
    ctx.beginPath();
    ctx.roundRect(10, -6, 12, 14, 5);
    ctx.fill();
    ctx.fillRect(-14, 12, 28, 7);
    ctx.restore();
  }

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, boxingPalette);
    ctx.clearRect(0, 0, W, H);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.35)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(W * 0.08, H * 0.64);
    ctx.lineTo(W * 0.92, H * 0.64);
    ctx.moveTo(W * 0.05, H * 0.73);
    ctx.lineTo(W * 0.95, H * 0.73);
    ctx.moveTo(W * 0.02, H * 0.82);
    ctx.lineTo(W * 0.98, H * 0.82);
    ctx.stroke();
    ctx.restore();
    final labelY = H * 0.095;
    seg(forceAll || mode == Mode.gameA, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron"';
      c.fillText('GAME A', W * 0.045, labelY);
    });
    seg(forceAll || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron"';
      c.fillText('GAME B', W * 0.045, labelY + H * 0.052);
    });
    seg(forceAll || mode == Mode.time, (c) {
      c.font = '900 ${(H * 0.042).floor()}px "Orbitron"';
      c.fillText('TIME', W * 0.22, labelY);
    });
    seg(forceAll || mode == Mode.gameA || mode == Mode.gameB, (c) {
      c.font = '900 ${(H * 0.042).floor()}px "Orbitron"';
      c.fillText('RD.$round', W * 0.22, labelY + H * 0.052);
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
    final dW = W * 0.04, dH = H * 0.098, sX = W * 0.39, sY = H * 0.055;
    for (var i = 0; i < 4; i++) {
      drawSevenSegmentDigit(ctx, sX + i * (dW * 1.32) + (i >= 2 ? dW * 0.24 : 0), sY, dW, dH, str[i], boxingPalette);
    }
    seg(colon, (c) {
      final cx = sX + dW * 2.65;
      c.beginPath();
      c.arc(cx, sY + dH * 0.32, dW * 0.11, 0, math.pi * 2);
      c.arc(cx, sY + dH * 0.68, dW * 0.11, 0, math.pi * 2);
      c.fill();
    });
    seg(forceAll || misses > 0, (c) {
      c.font = '900 ${(H * 0.044).floor()}px "Orbitron"';
      c.fillText('MISS', W * 0.72, labelY);
    });
    for (var m = 0; m < 3; m++) {
      seg(forceAll || m < misses, (c) {
        c.beginPath();
        c.arc(W * 0.735 + m * W * 0.068, H * 0.15, mn * 0.024, 0, math.pi * 2);
        c.fill();
      });
    }
    seg(true, (c) {
      c.font = '900 ${(H * 0.032).floor()}px "Orbitron"';
      c.fillText('BOSS HP', W * 0.05, H * 0.25);
    });
    for (var h = 0; h < bossMaxHp; h++) {
      seg(forceAll || h < bossHp, (c) => c.fillRect(W * 0.05 + h * 13, H * 0.27, 9, 10));
    }
    final upperReady = playerEnergy >= 4;
    final readyBlink = upperReady && ((_now / 160).floor() % 2 == 0);
    seg(forceAll || upperReady, (c) {
      c.font = '900 ${(H * 0.032).floor()}px "Orbitron"';
      c.fillText(upperReady ? 'UPPER READY!' : 'UPPER PWR', W * 0.71, H * 0.25);
    });
    for (var e = 0; e < 4; e++) {
      seg(forceAll || (e < playerEnergy && (!upperReady || readyBlink)), (c) => c.fillRect(W * 0.74 + e * 16, H * 0.27, 12, 10));
    }

    final sc = math.min(W / 760, H / 480) * 1.05;
    final isDown = bossState == 'KNOCKDOWN';
    final upperLaunchY = upperTimer > 0 ? -H * 0.065 : 0.0;
    final bx = W * 0.50, by = (isDown ? H * 0.62 : H * 0.45) + upperLaunchY;
    seg(forceAll || !isDown, (c) => _boss(c, bx, by, sc));
    seg(forceAll || bossState == 'STUNNED', (c) {
      c.font = '900 ${(H * 0.045).floor()}px "Orbitron"';
      c.textAlign = 'center';
      c.fillText('* DIZZY! *', bx, by - 62 * sc);
      c.textAlign = 'left';
    });
    seg(forceAll || koFlashTimer > 0, (c) {
      c.font = '900 ${(H * 0.065).floor()}px "Orbitron"';
      c.textAlign = 'center';
      c.fillText('* K.O.!! *', bx, H * 0.36);
      c.textAlign = 'left';
    });
    final leftArmX = bossState == 'WINDUP_L' ? bx - 84 * sc : (bossState == 'STRIKE_L' ? bx - 44 * sc : bx - 62 * sc);
    final leftArmY = bossState == 'WINDUP_L' ? by - 36 * sc : (bossState == 'STRIKE_L' ? by + 38 * sc : by + 6 * sc);
    final leftArmR = bossState == 'STRIKE_L' ? 23.0 : 16.0;
    seg(forceAll || !isDown, (c) => _fist(c, leftArmX, leftArmY, leftArmR, sc));
    final rightArmX = bossState == 'WINDUP_R' ? bx + 84 * sc : (bossState == 'STRIKE_R' ? bx + 44 * sc : bx + 62 * sc);
    final rightArmY = bossState == 'WINDUP_R' ? by - 36 * sc : (bossState == 'STRIKE_R' ? by + 38 * sc : by + 6 * sc);
    final rightArmR = bossState == 'STRIKE_R' ? 23.0 : 16.0;
    seg(forceAll || !isDown, (c) => _fist(c, rightArmX, rightArmY, rightArmR, sc));
    seg(forceAll || bossState == 'WINDUP_BEAM' || bossState == 'STRIKE_BEAM', (c) {
      c.beginPath();
      c.arc(bx, by + 6 * sc, 12 * sc, 0, math.pi * 2);
      c.fill();
      if (bossState == 'STRIKE_BEAM' || forceAll) c.fillRect(bx - 16 * sc, by + 14 * sc, 32 * sc, H * 0.38);
    });
    final pShiftX = playerStance == 'LEFT' ? -W * 0.18 : (playerStance == 'RIGHT' ? W * 0.18 : 0.0);
    final isGuarding = playerStance == 'GUARD';
    final lGloveY = isGuarding ? H * 0.64 : (jabTimer > 0 && jabSide == 0 ? H * 0.56 : H * 0.80);
    final rGloveY = isGuarding ? H * 0.64 : (upperTimer > 0 ? H * 0.44 : (jabTimer > 0 && jabSide == 1 ? H * 0.56 : H * 0.80));
    final rGloveScale = upperTimer > 0 ? 1.35 : 1.0;
    seg(true, (c) {
      _glove(c, W * 0.41 + pShiftX, lGloveY, sc, true);
      _glove(c, W * 0.59 + pShiftX, rGloveY, sc * rGloveScale, false);
    });
    seg(forceAll || upperTimer > 0, (c) {
      c.lineWidth = 3.5;
      c.beginPath();
      c.moveTo(bx - 36, by + 26);
      c.lineTo(bx - 52, by + 38);
      c.moveTo(bx, by + 30);
      c.lineTo(bx, by + 48);
      c.moveTo(bx + 36, by + 26);
      c.lineTo(bx + 52, by + 38);
      c.stroke();
    });
    if (mode == Mode.gameOver) {
      ctx.save();
      ctx.fillStyle = 'rgba(156,165,139,0.9)';
      ctx.roundRect(W * 0.22, H * 0.42, W * 0.56, H * 0.26, 8);
      ctx.fill();
      ctx.strokeStyle = '#181e15';
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.fillStyle = '#181e15';
      ctx.textAlign = 'center';
      ctx.font = '900 ${(H * 0.072).floor()}px "Orbitron"';
      ctx.fillText('GAME OVER', W * 0.5, H * 0.53);
      ctx.font = '700 ${(H * 0.04).floor()}px "Noto Sans TC"';
      ctx.fillText('HIGH SCORE: $highScore', W * 0.5, H * 0.62);
      ctx.restore();
    }
  }

  @override
  List<Object?> snapshot() => [
        mode, score, level, round, misses, playerStance, playerEnergy, jabSide, jabTimer, upperTimer, punchCooldownMs,
        bossHp, bossMaxHp, bossState, bossStateTicks, idleHitsTaken, koFlashTimer, bonusFlashTimer, levelUpFlashTimer,
        newRecordFlashTimer, maxFinaleTimer, aclFlashTimer, tickAccumulator, tickCount, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'LEFT':
        setStance('LEFT');
      case 'RIGHT':
        setStance('RIGHT');
      case 'DOWN':
        setStance('GUARD');
      case 'ACTION': // jab (Space / Z)
        idle ? startGame(lastPlayMode) : throwJab();
      case 'ACTION2': // uppercut (X / Enter)
        throwUppercut();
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
