// Dart port of star-fortress-gw.html (StarFortressGame).
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const fortressPalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');

class Laser {
  Laser(this.x, this.y, this.superReflected);
  int x, y;
  bool superReflected;
}

class Pos {
  Pos(this.x, this.y);
  int x, y;
}

class FortressSound extends PiezoEngine {
  FortressSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 760 : 640, 0.024, 'square', 0.038);
  void playMove() => playTone(1120, 0.028, 'square', 0.055);
  void playLaser() {
    playTone(1850, 0.03, 'square', 0.07, 0);
    playTone(1240, 0.04, 'square', 0.06, 0.025);
  }

  void playHit() {
    playTone(980, 0.045, 'square', 0.085, 0);
    playTone(1480, 0.06, 'square', 0.09, 0.04);
  }

  void playDeflect() => seq([1046, 1568, 2093, 2637], (_) => 0.045, 0.09, 0.035);
  void playWaveClear() => seq([784, 1046, 1318, 1568, 2093], (_) => 0.06, 0.095, 0.055);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(260, 0.12, 'sawtooth', 0.11, 0);
    playTone(165, 0.25, 'sawtooth', 0.12, 0.13);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class StarFortressGame implements GameCore {
  StarFortressGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
  });

  final FortressSound sound;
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
  int level = 1, wave = 1;
  bool newRecordBrokenThisRun = false;
  int misses = 0;
  int shipX = 2;
  double shieldTimer = 0;
  int shieldCooldown = 0;
  double fireCooldownMs = 0;
  List<int> bossCores = [2, 3, 2];
  List<int> bunkers = [2, 2, 2];
  List<Laser> playerLasers = [];
  List<Pos> enemyBolts = [];
  List<Pos> ufos = [];
  double waveClearTimer = 0, bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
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
    wave = 1;
    newRecordBrokenThisRun = false;
    misses = 0;
    shipX = 2;
    shieldTimer = 0;
    shieldCooldown = 0;
    fireCooldownMs = 0;
    bossCores = [2, 3, 2];
    bunkers = [2, 2, 2];
    playerLasers = [];
    enemyBolts = m == Mode.training ? [Pos(2, 1)] : [];
    ufos = [Pos(1, 1), Pos(3, 1)];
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
    bossCores = [2, 3, 2];
    ufos = [Pos(1, 1), Pos(3, 2)];
    playerLasers = [Laser(2, 2, false)];
    enemyBolts = [];
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    playerLasers = [];
    enemyBolts = [];
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  void moveShip(int d) {
    if (!_active) return;
    final n = math.max(0, math.min(4, shipX + d));
    if (n != shipX) {
      host.haptic('light');
      shipX = n;
      sound.playMove();
    }
  }

  void fireLaser() {
    if (!_active) return;
    if (playerLasers.length >= 3 || fireCooldownMs > 0) return;
    fireCooldownMs = 190;
    sound.playLaser();
    final uIdx = ufos.indexWhere((u) => u.x == shipX && u.y == 3);
    if (uIdx >= 0) {
      ufos.removeAt(uIdx);
      addScore(15);
      sound.playHit();
      return;
    }
    playerLasers.add(Laser(shipX, 3, false));
  }

  void activateShield() {
    if (!_active) return;
    if (shieldCooldown > 0) {
      sound.playMove();
      return;
    }
    shieldTimer = 420;
    shieldCooldown = 3;
    var deflected = false;
    for (var i = enemyBolts.length - 1; i >= 0; i--) {
      final b = enemyBolts[i];
      if (b.x == shipX && b.y >= 2) {
        enemyBolts.removeAt(i);
        playerLasers.add(Laser(shipX, math.min(3, b.y), true));
        deflected = true;
      }
    }
    if (deflected) {
      sound.playDeflect();
      host.haptic('success');
      addScore(40, {'deflect': true});
    } else {
      sound.playMove();
    }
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
    if (mode == Mode.training) return 620;
    final startMs = mode == Mode.gameB ? 500 : 620;
    final floorMs = mode == Mode.gameB ? 185 : 215;
    final p = math.min(1.0, score / 1600);
    final eased = p * p * (3 - 2 * p);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    if (shieldCooldown > 0) shieldCooldown--;
    for (var i = playerLasers.length - 1; i >= 0; i--) {
      if (i >= playerLasers.length) continue;
      final l = playerLasers[i];
      l.y--;
      final uIdx = ufos.indexWhere((u) => u.x == l.x && u.y == l.y);
      if (uIdx >= 0) {
        ufos.removeAt(uIdx);
        if (!l.superReflected) playerLasers.removeAt(i);
        addScore(l.superReflected ? 30 : 15);
        sound.playHit();
        continue;
      }
      if (l.y <= 0) {
        playerLasers.removeAt(i);
        final coreIdx = l.x - 1;
        if (coreIdx >= 0 && coreIdx <= 2 && bossCores[coreIdx] > 0) {
          bossCores[coreIdx] = math.max(0, bossCores[coreIdx] - (l.superReflected ? 2 : 1));
          addScore(l.superReflected ? 50 : 25);
          sound.playHit();
          if (bossCores.every((hp) => hp == 0)) {
            wave++;
            waveClearTimer = 900;
            final coreHp = math.min(5, 2 + wave ~/ 2);
            bossCores = [coreHp, coreHp + 1, coreHp];
            bunkers = [2, 2, 2];
            host.haptic('success');
            addScore(100, {'wave_clear': true});
            sound.playWaveClear();
          }
        } else {
          addScore(5);
        }
      }
    }
    for (var i = enemyBolts.length - 1; i >= 0; i--) {
      if (i >= enemyBolts.length) continue;
      final b = enemyBolts[i];
      b.y++;
      if (b.y == 3 && (b.x == 1 || b.x == 2 || b.x == 3) && bunkers[b.x - 1] > 0) {
        bunkers[b.x - 1]--;
        enemyBolts.removeAt(i);
        sound.playHit();
        continue;
      }
      if (b.y >= 4) {
        enemyBolts.removeAt(i);
        if (b.x == shipX) {
          if (shieldTimer > 0) {
            playerLasers.add(Laser(shipX, 3, true));
            addScore(40, {'deflect': true});
            sound.playDeflect();
          } else {
            handleMiss();
          }
        }
      }
    }
    if (tickCount % 2 == 0) {
      for (var i = ufos.length - 1; i >= 0; i--) {
        final u = ufos[i];
        if (random() < 0.45 && u.y < 3) {
          u.y++;
        } else {
          u.x = math.max(0, math.min(4, u.x + (random() < 0.5 ? -1 : 1)));
        }
      }
    }
    final maxBolts = mode == Mode.gameB ? 4 : 3;
    if (enemyBolts.length < maxBolts && (tickCount % 2 == 0 || mode == Mode.gameB)) {
      final activeCores = [1, 2, 3].where((c) => bossCores[c - 1] > 0).toList();
      if (activeCores.isNotEmpty) {
        final col = activeCores[(random() * activeCores.length).floor()];
        if (!enemyBolts.any((b) => b.x == col && b.y <= 1)) enemyBolts.add(Pos(col, 1));
      }
    }
    if (ufos.length < 3 && tickCount % 3 == 0) {
      final col = (random() * 5).floor();
      if (!ufos.any((u) => u.x == col && u.y == 1)) ufos.add(Pos(col, 1));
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
    shieldTimer = dec(shieldTimer);
    fireCooldownMs = dec(fireCooldownMs);
    waveClearTimer = dec(waveClearTimer);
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
          Pos? bolt;
          for (final b in enemyBolts) {
            if (b.y >= 1) {
              bolt = b;
              break;
            }
          }
          if (bolt != null) {
            if (bolt.x != shipX) {
              moveShip(bolt.x > shipX ? 1 : -1);
            } else if (bolt.y >= 2) {
              activateShield();
            }
          } else {
            var tgt = 2;
            for (final c in [1, 2, 3]) {
              if (bossCores[c - 1] > 0) {
                tgt = c;
                break;
              }
            }
            if (shipX != tgt) {
              moveShip(tgt > shipX ? 1 : -1);
            } else {
              fireLaser();
            }
          }
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 650) {
        demoTimer = 0;
        shipX = (shipX + 1) % 5;
        playerLasers = [Laser(shipX, 2, false)];
      }
    }
  }

  void _ufo(Ctx2D ctx, double x, double y, double scale) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);
    ctx.beginPath();
    ctx.arc(0, -3, 8, math.pi, 0);
    ctx.fill();
    ctx.beginPath();
    ctx.ellipse(0, 1, 17, 5, 0, 0, math.pi * 2);
    ctx.fill();
    ctx.fillStyle = '#97a086';
    ctx.fillRect(-9, 0, 4, 2.5);
    ctx.fillRect(-2, 0, 4, 2.5);
    ctx.fillRect(5, 0, 4, 2.5);
    ctx.fillStyle = '#181e15';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(-10, 5);
    ctx.lineTo(-13, 10);
    ctx.moveTo(10, 5);
    ctx.lineTo(13, 10);
    ctx.stroke();
    ctx.restore();
  }

  void _starfighter(Ctx2D ctx, double x, double y, double scale) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);
    ctx.beginPath();
    ctx.moveTo(0, -18);
    ctx.lineTo(5, -6);
    ctx.lineTo(22, 8);
    ctx.lineTo(22, 13);
    ctx.lineTo(7, 8);
    ctx.lineTo(5, 14);
    ctx.lineTo(-5, 14);
    ctx.lineTo(-7, 8);
    ctx.lineTo(-22, 13);
    ctx.lineTo(-22, 8);
    ctx.lineTo(-5, -6);
    ctx.closePath();
    ctx.fill();
    ctx.fillRect(-16, -2, 3, 10);
    ctx.fillRect(13, -2, 3, 10);
    ctx.fillStyle = '#97a086';
    ctx.fillRect(-2, -6, 4, 7);
    ctx.restore();
  }

  double _colX(double W, int col) => W * 0.16 + col * (W * 0.17);

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, fortressPalette);
    ctx.clearRect(0, 0, W, H);
    final forceAll = aclFlashTimer > 0 || (maxFinaleTimer > 0 && (maxFinaleTimer / 140).floor() % 2 == 0);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.28)';
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(W * 0.06, H * 0.92);
    ctx.lineTo(W * 0.94, H * 0.92);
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
      c.fillText('WV.$wave', W * 0.22, labelY + H * 0.052);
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
      drawSevenSegmentDigit(ctx, sX + i * (dW * 1.32) + (i >= 2 ? dW * 0.24 : 0), sY, dW, dH, str[i], fortressPalette);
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
      c.beginPath();
      c.moveTo(W * 0.16, H * 0.27);
      c.lineTo(W * 0.24, H * 0.22);
      c.lineTo(W * 0.76, H * 0.22);
      c.lineTo(W * 0.84, H * 0.27);
      c.lineTo(W * 0.78, H * 0.30);
      c.lineTo(W * 0.22, H * 0.30);
      c.closePath();
      c.fill();
      c.fillRect(W * 0.12, H * 0.25, 16, 8);
      c.fillRect(W * 0.88 - 16, H * 0.25, 16, 8);
    });
    const cols = [1, 2, 3];
    for (var idx = 0; idx < 3; idx++) {
      final cx = _colX(W, cols[idx]), hp = bossCores[idx];
      seg(forceAll || hp > 0, (c) {
        c.beginPath();
        c.arc(cx, H * 0.32, mn * 0.036, 0, math.pi);
        c.fill();
        for (var h = 0; h < hp; h++) {
          c.fillRect(cx - 12 + h * 6, H * 0.24, 4, 5);
        }
      });
    }
    final sc = math.min(W / 760, H / 480) * 1.05;
    final rowYs = [H * 0.43, H * 0.55, H * 0.67];
    for (var col = 0; col < 5; col++) {
      final cx = _colX(W, col);
      for (var r = 0; r < 3; r++) {
        final yStep = r + 1;
        Pos? ufo;
        for (final u in ufos) {
          if (u.x == col && u.y == yStep) {
            ufo = u;
            break;
          }
        }
        Laser? pLaser;
        for (final l in playerLasers) {
          if (l.x == col && l.y == yStep) {
            pLaser = l;
            break;
          }
        }
        Pos? eBolt;
        for (final b in enemyBolts) {
          if (b.x == col && b.y == yStep) {
            eBolt = b;
            break;
          }
        }
        seg(forceAll || ufo != null, (c) => _ufo(c, cx, rowYs[r], sc));
        seg(forceAll || pLaser != null, (c) {
          final w = pLaser != null && pLaser.superReflected ? 8.0 : 4.0;
          c.fillRect(cx - w / 2, rowYs[r] - 13, w, 26);
          if (pLaser != null && pLaser.superReflected) {
            c.beginPath();
            c.moveTo(cx - 10, rowYs[r] - 4);
            c.lineTo(cx, rowYs[r] - 16);
            c.lineTo(cx + 10, rowYs[r] - 4);
            c.fill();
          }
        });
        seg(forceAll || eBolt != null, (c) {
          c.beginPath();
          c.moveTo(cx - 3, rowYs[r] - 10);
          c.lineTo(cx + 5, rowYs[r] - 2);
          c.lineTo(cx - 2, rowYs[r] + 2);
          c.lineTo(cx + 4, rowYs[r] + 11);
          c.lineWidth = 3;
          c.stroke();
        });
      }
    }
    for (var idx = 0; idx < 3; idx++) {
      final cx = _colX(W, cols[idx]), bHp = bunkers[idx];
      seg(forceAll || bHp > 0, (c) {
        c.beginPath();
        c.moveTo(cx - 20, H * 0.76);
        c.lineTo(cx - 14, H * 0.72);
        c.lineTo(cx + 14, H * 0.72);
        c.lineTo(cx + 20, H * 0.76);
        c.closePath();
        c.fill();
      });
    }
    for (var col = 0; col < 5; col++) {
      final cx = _colX(W, col);
      final act = forceAll || (mode != Mode.gameOver && shipX == col);
      seg(act, (c) => _starfighter(c, cx, H * 0.85, sc));
      seg(forceAll || (shieldTimer > 0 && shipX == col), (c) {
        c.beginPath();
        c.arc(cx, H * 0.83, 25, math.pi * 1.1, math.pi * 1.9);
        c.lineWidth = 3.5;
        c.stroke();
      });
    }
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
        mode, score, level, wave, misses, shipX, shieldTimer, shieldCooldown, fireCooldownMs, List<int>.of(bossCores),
        List<int>.of(bunkers), playerLasers.map((l) => [l.x, l.y, l.superReflected ? 1 : 0]).toList(),
        enemyBolts.map((b) => [b.x, b.y]).toList(), ufos.map((u) => [u.x, u.y]).toList(), waveClearTimer,
        bonusFlashTimer, levelUpFlashTimer, newRecordFlashTimer, maxFinaleTimer, aclFlashTimer, tickAccumulator,
        tickCount, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    final idle = mode == Mode.time || mode == Mode.gameOver;
    switch (action) {
      case 'LEFT':
        moveShip(-1);
      case 'RIGHT':
        moveShip(1);
      case 'ACTION': // fire (Space / Z)
        idle ? startGame(lastPlayMode) : fireLaser();
      case 'ACTION2': // shield (X / Enter)
        activateShield();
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
