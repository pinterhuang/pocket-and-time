// Dart port of fire-brigade-gw.html (FireBrigadeGame).
import 'dart:math' as math;

import '../../core/ctx2d.dart';
import '../../core/game_core.dart';
import '../../core/lcd.dart';
import '../../core/piezo.dart';

const firePalette = LcdPalette('rgba(20,26,17,0.23)', '#181e15', 'rgba(24,30,21,0.08)');

class PathNode {
  const PathNode(this.nx, this.ny, this.bounceStation, this.pose);
  final double nx, ny;
  final int bounceStation;
  final String pose;
}

const highWindowPath = <PathNode>[
  PathNode(0.16, 0.34, -1, 'JUMP'), PathNode(0.22, 0.51, -1, 'FALL'),
  PathNode(0.28, 0.72, 0, 'BOUNCE'), PathNode(0.34, 0.45, -1, 'BOUNCE'),
  PathNode(0.41, 0.36, -1, 'JUMP'), PathNode(0.47, 0.52, -1, 'FALL'),
  PathNode(0.52, 0.72, 1, 'BOUNCE'), PathNode(0.58, 0.48, -1, 'BOUNCE'),
  PathNode(0.64, 0.40, -1, 'JUMP'), PathNode(0.70, 0.54, -1, 'FALL'),
  PathNode(0.75, 0.72, 2, 'BOUNCE'), PathNode(0.81, 0.52, -1, 'BOUNCE'),
  PathNode(0.87, 0.58, -1, 'DIVE'),
];
final midWindowPath = <PathNode>[
  const PathNode(0.18, 0.54, -1, 'JUMP'),
  const PathNode(0.28, 0.72, 0, 'BOUNCE'),
  ...highWindowPath.sublist(3),
];
const stationX = [0.28, 0.52, 0.75];

class Jumper {
  Jumper(this.pathType, this.step, this.isCat);
  String pathType;
  int step;
  bool isCat;
}

class Crash {
  Crash(this.station, this.timer);
  int station;
  double timer;
}

class FireSound extends PiezoEngine {
  FireSound(super.out);
  void playTick(int p) => playTone(p % 2 == 0 ? 720 : 600, 0.025, 'square', 0.04);
  void playMove() => playTone(1150, 0.028, 'square', 0.055);
  void playBounce(int i) {
    final f = [1046.0, 1318.0, 1568.0][math.min(2, i)];
    playTone(f, 0.045, 'square', 0.09, 0);
    playTone(f * 1.25, 0.055, 'square', 0.09, 0.045);
  }

  void playRescue() => seq([1318, 1568, 2093, 2637], (_) => 0.055, 0.095, 0.05);
  void playBonus() => seq([1046, 1318, 1568, 2093, 1568, 2093], (_) => 0.06, 0.09, 0.06);
  void playNewRecord() => seq([1046, 1046, 1318, 1568, 2093, 1568, 2093], (i) => i == 6 ? 0.16 : 0.055, 0.095, 0.065);
  void playLevelUp() => seq([784, 988, 1175, 1568], (_) => 0.055, 0.085, 0.055);
  void playMaxFinale() => seq([1046, 1318, 1568, 2093, 2637, 2093, 1568, 2093, 2637], (_) => 0.07, 0.1, 0.07);
  void playMiss() {
    playTone(310, 0.12, 'sawtooth', 0.11, 0);
    playTone(165, 0.25, 'sawtooth', 0.12, 0.22);
  }

  void playStart() => seq([523, 659, 784, 1046], (_) => 0.06, 0.08, 0.065);
  void playGameOver() => seq([784, 659, 523, 392, 294], (_) => 0.11, 0.09, 0.11);
}

class FireBrigadeGame implements GameCore {
  FireBrigadeGame({
    required this.sound,
    required this.host,
    required this.random,
    required this.clock,
    this.highScore = 0,
    this.onSaveHighScore,
    this.onUiChanged,
    this.onHardwarePress,
  });

  final FireSound sound;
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
  int station = 0;
  double trampolineDipTimer = 0;
  List<Jumper> jumpers = [];
  Crash? crashEffect;
  double trainingRemainingMs = 0;
  String trainingHint = '';
  double ambulanceFlashTimer = 0, bonusFlashTimer = 0, levelUpFlashTimer = 0, newRecordFlashTimer = 0, maxFinaleTimer = 0, aclFlashTimer = 0;
  double tickAccumulator = 0;
  int tickCount = 0, spawnCooldown = 0;
  double? _lastFrameTime;
  double demoTimer = 0, _runStartMs = 0, _now = 0;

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
    jumpers = [];
    station = 0;
    crashEffect = null;
    tickAccumulator = 0;
    tickCount = 0;
    spawnCooldown = 0;
    _runStartMs = _now;
    if (m == Mode.training) {
      trainingRemainingMs = 30000;
      trainingHint = 'BOUNCE 3 TIMES TO AMBULANCE!';
      jumpers.add(Jumper('HIGH', 0, true));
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
    crashEffect = null;
    jumpers = [Jumper('HIGH', 1, false), Jumper('HIGH', 7, true)];
    _ui();
  }

  void aclReset() {
    sound.init();
    score = 0;
    misses = 0;
    jumpers = [];
    mode = Mode.time;
    aclFlashTimer = 450;
    _ui();
    sound.playTone(1046, 0.15, 'square', 0.08);
    host.haptic('medium');
  }

  void moveFirefighters(int d, [bool isBot = false]) {
    if (mode != Mode.gameA && mode != Mode.gameB && !(isBot && mode == Mode.training)) return;
    final n = math.max(0, math.min(2, station + d));
    if (n != station) {
      if (isBot) _pressBtn(d < 0 ? 'btnLeft' : 'btnRight');
      station = n;
      sound.playMove();
    }
  }

  List<PathNode> getPathArray(String t) => t == 'MID' ? midWindowPath : highWindowPath;

  List<List<int>> computeFutureLandings(String pathType, int currentStep, int baseTick) {
    final path = getPathArray(pathType);
    final schedule = <List<int>>[];
    for (var s = currentStep; s < path.length; s++) {
      if (path[s].bounceStation >= 0) schedule.add([baseTick + (s - currentStep), path[s].bounceStation]);
    }
    return schedule;
  }

  bool isSpawnScheduleSafe(String candidatePathType) {
    final cand = computeFutureLandings(candidatePathType, 0, tickCount);
    for (final ex in jumpers) {
      final exL = computeFutureLandings(ex.pathType, ex.step, tickCount);
      for (final c in cand) {
        for (final e in exL) {
          final diff = (c[0] - e[0]).abs();
          if (diff == 0 || (c[1] != e[1] && diff < 2)) return false;
        }
      }
    }
    return true;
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

  int getCurrentTickInterval() {
    if (mode == Mode.training) return 600;
    final startMs = mode == Mode.gameB ? 540 : 680;
    final floorMs = mode == Mode.gameB ? 165 : 190;
    final progress = math.min(1.0, score / 1600);
    final eased = progress * progress * (3 - 2 * progress);
    return (startMs - (startMs - floorMs) * eased).round();
  }

  void advanceGameTick() {
    tickCount++;
    sound.playTick(tickCount);
    for (var i = jumpers.length - 1; i >= 0; i--) {
      if (i >= jumpers.length) continue;
      final j = jumpers[i];
      final path = getPathArray(j.pathType);
      final node = j.step < path.length ? path[j.step] : null;
      if (node != null && node.bounceStation >= 0) {
        if (station == node.bounceStation) {
          trampolineDipTimer = 180;
          if (mode != Mode.training) addScore(j.isCat ? 30 : 10);
          sound.playBounce(node.bounceStation);
        } else {
          final ms = node.bounceStation;
          jumpers.removeAt(i);
          if (mode != Mode.training) {
            misses++;
            crashEffect = Crash(ms, 750);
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
          continue;
        }
      }
      j.step++;
      if (j.step >= path.length) {
        jumpers.removeAt(i);
        ambulanceFlashTimer = 520;
        if (mode != Mode.training) {
          host.haptic('success');
          addScore(j.isCat ? 100 : 50, {'cat_rescue': j.isCat});
        }
        sound.playRescue();
      }
    }
    if (spawnCooldown > 0) {
      spawnCooldown--;
    } else {
      final maxSim = mode == Mode.training
          ? 1
          : (score >= 1000 ? 4 : (mode == Mode.gameB ? math.min(4, 2 + score ~/ 150) : math.min(3, 1 + score ~/ 120)));
      if (jumpers.length < maxSim) {
        final cands = mode == Mode.gameB ? (random() < 0.5 ? ['MID', 'HIGH'] : ['HIGH', 'MID']) : ['HIGH'];
        String? safe;
        for (final t in cands) {
          if (!jumpers.any((ex) => ex.step <= 1) && isSpawnScheduleSafe(t)) {
            safe = t;
            break;
          }
        }
        if (safe != null) {
          jumpers.add(Jumper(safe, 0, (mode == Mode.gameB || mode == Mode.training) && random() < 0.25));
          spawnCooldown = mode == Mode.training ? 4 : (mode == Mode.gameB ? 2 : 3);
        } else {
          spawnCooldown = 1;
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
    trampolineDipTimer = dec(trampolineDipTimer);
    ambulanceFlashTimer = dec(ambulanceFlashTimer);
    bonusFlashTimer = dec(bonusFlashTimer);
    levelUpFlashTimer = dec(levelUpFlashTimer);
    newRecordFlashTimer = dec(newRecordFlashTimer);
    maxFinaleTimer = dec(maxFinaleTimer);
    if (crashEffect != null) {
      crashEffect!.timer -= dt;
      if (crashEffect!.timer <= 0) crashEffect = null;
    }
    if (mode == Mode.training) {
      trainingRemainingMs = math.max(0.0, trainingRemainingMs - dt);
      if (trainingRemainingMs <= 0) enterTimeMode();
    }
    if (mode == Mode.gameA || mode == Mode.gameB || mode == Mode.training) {
      tickAccumulator += dt;
      final interval = getCurrentTickInterval();
      if (tickAccumulator >= interval) {
        tickAccumulator -= interval;
        advanceGameTick();
        if (mode == Mode.training && jumpers.isNotEmpty) {
          final j = jumpers[0];
          final path = getPathArray(j.pathType);
          for (var s = j.step; s < path.length; s++) {
            if (path[s].bounceStation >= 0) {
              if (station != path[s].bounceStation) {
                final dir = path[s].bounceStation > station ? 1 : -1;
                trainingHint = 'MOVE STRETCHER [${dir > 0 ? '▶' : '◀'}]';
                moveFirefighters(dir, true);
              } else {
                trainingHint = 'STATION ${station + 1} READY!';
              }
              break;
            }
          }
        }
      }
    } else if (mode == Mode.time) {
      demoTimer += dt;
      if (demoTimer >= 620) {
        demoTimer = 0;
        for (final j in jumpers) {
          final p = getPathArray(j.pathType);
          j.step = (j.step + 1) % p.length;
          final n = p[j.step];
          if (n.bounceStation >= 0) {
            station = n.bounceStation;
            trampolineDipTimer = 180;
          }
          if (j.step == p.length - 1) ambulanceFlashTimer = 350;
        }
      }
    }
  }

  @override
  void render(Ctx2D ctx, double W, double H, [int screen = 0]) {
    final mn = math.min(W, H);
    void seg(bool act, void Function(Ctx2D) fn) => drawSegment(ctx, act, fn, firePalette);
    ctx.clearRect(0, 0, W, H);
    ctx.save();
    ctx.strokeStyle = 'rgba(32,38,28,0.42)';
    ctx.lineWidth = math.max(2.0, W * 0.0038);
    ctx.beginPath();
    ctx.moveTo(W * 0.04, H * 0.22);
    ctx.lineTo(W * 0.145, H * 0.22);
    ctx.lineTo(W * 0.145, H * 0.92);
    ctx.moveTo(W * 0.03, H * 0.92);
    ctx.lineTo(W * 0.97, H * 0.92);
    ctx.stroke();
    ctx.strokeRect(W * 0.075, H * 0.28, W * 0.055, H * 0.095);
    ctx.strokeRect(W * 0.075, H * 0.48, W * 0.055, H * 0.095);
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
          ctx, W * 0.39 + i * (W * 0.04 * 1.32) + (i >= 2 ? W * 0.01 : 0), H * 0.055, W * 0.04, H * 0.098, disp[i], firePalette);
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
        c.arc(W * 0.735 + m * W * 0.068, H * 0.152, mn * 0.025, 0, math.pi * 2);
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
    for (var idx = 0; idx < highWindowPath.length; idx++) {
      final node = highWindowPath[idx];
      Jumper? matched;
      for (final j in jumpers) {
        if (j.pathType == 'HIGH' && j.step == idx) {
          matched = j;
          break;
        }
      }
      _human(ctx, W * node.nx, H * node.ny, W, H, node.pose, forceAll || (matched != null && !matched.isCat));
      _cat(ctx, W * node.nx, H * node.ny, W, H, node.pose, forceAll || (matched != null && matched.isCat));
    }
    final mid0 = midWindowPath[0];
    Jumper? midM;
    for (final j in jumpers) {
      if (j.pathType == 'MID' && j.step == 0) {
        midM = j;
        break;
      }
    }
    _human(ctx, W * mid0.nx, H * mid0.ny, W, H, mid0.pose, forceAll || (midM != null && !midM.isCat));
    _cat(ctx, W * mid0.nx, H * mid0.ny, W, H, mid0.pose, forceAll || (midM != null && midM.isCat));
    for (var st = 0; st < 3; st++) {
      final act = forceAll || (mode != Mode.gameOver && station == st);
      final dip = forceAll || (trampolineDipTimer > 0 && station == st);
      seg(act, (c) {
        c.save();
        c.translate(W * stationX[st], H * 0.845);
        final s = mn * 0.0031;
        c.scale(s, s);
        for (final sd in [-1, 1]) {
          c.beginPath();
          c.roundRect(sd * 22.0 - 5, -10, 10, 18, 3);
          c.fill();
          c.beginPath();
          c.arc(sd * 22.0, -17, 5, 0, math.pi * 2);
          c.fill();
        }
        c.lineWidth = 4;
        c.beginPath();
        c.moveTo(-13, -2);
        if (dip) {
          c.quadraticCurveTo(0, 10, 13, -2);
        } else {
          c.lineTo(13, -2);
        }
        c.stroke();
        c.restore();
      });
    }
    seg(true, (c) {
      c.save();
      c.translate(W * 0.905, H * 0.80);
      final s = mn * 0.0031;
      c.scale(s, s);
      c.beginPath();
      c.roundRect(-18, -16, 36, 26, 5);
      c.fill();
      c.restore();
    });
    seg(forceAll || ambulanceFlashTimer > 0, (c) {
      c.save();
      c.translate(W * 0.905, H * 0.735);
      final s = mn * 0.0031;
      c.scale(s, s);
      c.beginPath();
      c.arc(0, 0, 5, math.pi, 0);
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

  void _human(Ctx2D ctx, double x, double y, double W, double H, String pose, bool act) {
    drawSegment(ctx, act, (c) {
      c.save();
      c.translate(x, y);
      final s = math.min(W, H) * 0.0029;
      c.scale(s, s);
      c.beginPath();
      c.arc(0, -13, 5.5, 0, math.pi * 2);
      c.fill();
      c.beginPath();
      c.roundRect(-4.5, -6, 9, 13, 3);
      c.fill();
      c.lineWidth = 3.6;
      c.beginPath();
      if (pose == 'BOUNCE') {
        c.moveTo(-4, -4);
        c.lineTo(-14, -12);
        c.moveTo(4, -4);
        c.lineTo(14, -12);
      } else {
        c.moveTo(-4, -3);
        c.lineTo(-12, -9);
        c.moveTo(4, -3);
        c.lineTo(12, 3);
      }
      c.stroke();
      c.restore();
    }, firePalette);
  }

  void _cat(Ctx2D ctx, double x, double y, double W, double H, String pose, bool act) {
    drawSegment(ctx, act, (c) {
      c.save();
      c.translate(x + W * 0.011, y - H * 0.018);
      final s = math.min(W, H) * 0.0028;
      c.scale(s, s);
      c.beginPath();
      c.ellipse(0, 2, 10.5, 6.5, -0.15, 0, math.pi * 2);
      c.fill();
      c.beginPath();
      c.arc(8, -6, 6, 0, math.pi * 2);
      c.fill();
      c.restore();
    }, firePalette);
  }

  @override
  List<Object?> snapshot() => [
        mode, score, level, misses, station, trampolineDipTimer,
        jumpers.map((j) => [j.pathType, j.step, j.isCat ? 1 : 0]).toList(),
        crashEffect == null ? null : [crashEffect!.station, crashEffect!.timer],
        tickAccumulator, tickCount, spawnCooldown, ambulanceFlashTimer, bonusFlashTimer, levelUpFlashTimer,
        newRecordFlashTimer, maxFinaleTimer, aclFlashTimer, trainingRemainingMs, trainingHint, demoTimer, highScore,
      ];

  @override
  void input(String action) {
    switch (action) {
      case 'LEFT':
        moveFirefighters(-1);
      case 'RIGHT':
        moveFirefighters(1);
      case 'ACTION':
      case 'ACTION2':
      case 'START':
        if (mode == Mode.time || mode == Mode.gameOver) startGame(lastPlayMode);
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
