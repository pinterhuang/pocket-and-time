#!/usr/bin/env node
// Oracle harness: runs an ORIGINAL game (*-gw.html) headlessly with a seeded RNG,
// fake clock and recording canvas, then dumps a trace that the Dart port must
// reproduce exactly.
//
//   node tool/js_trace.js gen   <game> <scenario.json>      # run bot, record inputs
//   node tool/js_trace.js trace <game> <scenario.json> <out.json>
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..', '..');
const GAMES = {
  cat: { html: 'cat-and-mouse-gw.html', cls: 'CatAndMouseGame' },
  chef: { html: 'octo-chef-gw.html', cls: 'OctoChefGame' },
  fire: { html: 'fire-brigade-gw.html', cls: 'FireBrigadeGame' },
  astro: { html: 'astro-sweeper-gw.html', cls: 'AstroSweeperGame' },
  fortress: { html: 'star-fortress-gw.html', cls: 'StarFortressGame' },
  maze: { html: 'phantom-maze-gw.html', cls: 'PhantomMazeGame', dual: true },
  boxing: { html: 'mecha-boxing-gw.html', cls: 'MechaBoxingGame' },
  diver: { html: 'pearl-diver-gw.html', cls: 'PearlDiverGame', dual: true, exports: ['DIVER_SLOTS'] },
};

// Actions shared by every cartridge (buttons + keyboard "start").
function common(g, a) {
  if (a === 'START') { if (g.mode === 'TIME' || g.mode === 'GAME_OVER') g.startGame(g.lastPlayMode); }
  else if (a === 'GAME_A') g.startGame('GAME_A');
  else if (a === 'GAME_B') g.startGame('GAME_B');
  else if (a === 'TIME') g.enterTimeMode();
  else if (a === 'ACL') g.aclReset();
  else if (a === 'TRAINING') g.startGame('TRAINING');
  else return false;
  return true;
}
const idle = g => g.mode === 'TIME' || g.mode === 'GAME_OVER';

const FRAME_MS = 1000 / 60;
const SEED = 12345;

function lcg(seed) {
  let s = seed >>> 0;
  return () => { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; };
}
const norm = v => (typeof v === 'number' ? Number(v.toFixed(6)) : v);

function makeCtx(L) {
  const methods = ['save', 'restore', 'translate', 'scale', 'rotate', 'beginPath', 'closePath', 'moveTo', 'lineTo', 'arc',
    'ellipse', 'quadraticCurveTo', 'bezierCurveTo', 'roundRect', 'fill', 'stroke', 'fillRect', 'strokeRect', 'clearRect', 'fillText'];
  const target = {};
  methods.forEach(m => { target[m] = (...a) => { L.push([m, ...a.map(norm)]); }; });
  return new Proxy(target, { set(t, k, v) { L.push(['set', k, norm(v)]); return true; }, get(t, k) { return t[k]; } });
}

function boot(gameKey) {
  const def = GAMES[gameKey];
  const html = fs.readFileSync(path.join(ROOT, def.html), 'utf8');
  const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]);
  const extra = (def.exports || []).map(n => `${n}`).join(', ');
  const src = scripts[scripts.length - 1] + `\n;globalThis.__G = { CLS: ${def.cls}, SND: PiezoSoundEngine, X: { ${extra} } };`;
  const log = [];
  let frame = 0, clockNow = 0, seq = 0;
  const timers = [];
  const el = () => ({ classList: { add() {}, remove() {}, toggle() {} }, textContent: '', style: {}, addEventListener() {} });
  const nCanvas = def.dual ? 2 : 1;
  const opsLogs = [], canvases = [];
  for (let k = 0; k < nCanvas; k++) {
    const ops = []; opsLogs.push(ops);
    canvases.push({
      width: 800, height: 525, getContext: () => makeCtx(ops),
      parentElement: { getBoundingClientRect: () => ({ width: 800, height: 525 }) },
    });
  }
  class FakeDate { getHours() { return 12; } getMinutes() { return 34; } getSeconds() { return 56; } static now() { return 0; } }
  const sandbox = {
    console, FakeDate, Date: FakeDate,
    document: { getElementById: () => el(), addEventListener() {} },
    performance: { now: () => clockNow }, requestAnimationFrame() {}, clearTimeout() {},
    setTimeout: (fn, ms = 0) => { timers.push({ due: clockNow + ms, seq: seq++, fn }); return seq; },
    localStorage: { getItem: () => null, setItem() {} },
    devicePixelRatio: 1, addEventListener() {},
    __rand: lcg(SEED),
    parent: { postMessage: m => { if (m && m.source === 'RETRO_CARTRIDGE') log.push(['host', frame, m.type, JSON.parse(JSON.stringify(m.payload ?? null))]); } },
  };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext('Math.random = __rand;', sandbox);
  vm.runInContext(src, sandbox, { filename: def.html });
  const { CLS, SND, X } = sandbox.__G;
  SND.prototype.playTone = function (f, d = 0.05, t = 'square', v = 0.08, dl = 0) { if (this.muted) return; log.push(['tone', frame, norm(f), norm(d), t, norm(v), norm(dl)]); };
  const game = new CLS(...canvases);
  const fireTimers = now => {
    for (;;) {
      let next = null;
      for (const t of timers) if (t.due <= now && (!next || t.due < next.due || (t.due === next.due && t.seq < next.seq))) next = t;
      if (!next) return;
      timers.splice(timers.indexOf(next), 1); next.fn();
    }
  };
  return { game, canvases, log, opsLogs, X, fireTimers, setClock: n => { clockNow = n; }, setFrame: f => { frame = f; } };
}

// ---- per-game adapters -------------------------------------------------
const ADAPT = {
  cat: {
    act(g, a) {
      if (['UP', 'DOWN', 'LEFT', 'RIGHT'].includes(a)) g.moveCat(a);
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.catLane, g.mice.map(m => [m.lane, m.step, m.isGolden ? 1 : 0]),
        g.tickAccumulator, g.tickCount, g.spawnCooldown, g.catSwipeTimer, g.catSwipeLane, g.bonusFlashTimer,
        g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer, g.trainingRemainingMs,
        g.trainingHint, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      const out = [];
      if ((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90)) {
        const m = [...g.mice].sort((a, b) => b.step - a.step)[0];
        if (m && m.step >= 2 && rnd() >= err) {
          const curR = g.catLane >= 2, curB = g.catLane % 2 === 1, tR = m.lane >= 2, tB = m.lane % 2 === 1;
          if (curB !== tB) out.push(tB ? 'DOWN' : 'UP');
          if (curR !== tR) out.push(tR ? 'RIGHT' : 'LEFT');
        }
      }
      return out;
    },
  },
  chef: {
    act(g, a) {
      if (a === 'LEFT') g.moveChef(-1);
      else if (a === 'RIGHT') g.moveChef(1);
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.triggerFlipAction(); }
      else if (a === 'ACTION2') { if (idle(g)) g.startGame(g.lastPlayMode); else g.triggerServeAction(); }
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.chefLane, g.foods.map(f => [f.lane, f.y, f.dir, f.bounces, f.type]),
        g.tickAccumulator, g.tickCount, g.spawnCooldown, g.panFlipTimer, g.serveTossTimer, g.octoActiveLane, g.octoTossTimer,
        g.dogSnapLane, g.dogSnapTimer, g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer,
        g.aclFlashTimer, g.trainingRemainingMs, g.trainingHint, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (!g.foods.length || rnd() < err) return [];
      let t = g.foods[0]; for (const x of g.foods) if (x.y > t.y) t = x;
      if (g.chefLane !== t.lane) return [t.lane > g.chefLane ? 'RIGHT' : 'LEFT'];
      if (t.bounces >= 2 && t.y >= 2) return ['ACTION2'];
      if (t.y >= 2 && f % 5 === 0) return ['ACTION'];
      return [];
    },
  },
  fire: {
    act(g, a) {
      if (a === 'LEFT') g.moveFirefighters(-1);
      else if (a === 'RIGHT') g.moveFirefighters(1);
      else if (a === 'ACTION' || a === 'ACTION2') { if (idle(g)) g.startGame(g.lastPlayMode); }
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.station, g.trampolineDipTimer, g.jumpers.map(j => [j.pathType, j.step, j.isCat ? 1 : 0]),
        g.crashEffect ? [g.crashEffect.station, g.crashEffect.timer] : null, g.tickAccumulator, g.tickCount, g.spawnCooldown,
        g.ambulanceFlashTimer, g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer,
        g.trainingRemainingMs, g.trainingHint, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (!g.jumpers.length || rnd() < err) return [];
      // go to the station of the soonest landing among all jumpers
      let best = null;
      for (const j of g.jumpers) {
        const path = g.getPathArray(j.pathType);
        for (let s = j.step; s < path.length; s++) if (path[s].bounceStation >= 0) { if (!best || s - j.step < best.d) best = { d: s - j.step, st: path[s].bounceStation }; break; }
      }
      if (best) { if (best.st > g.station) return ['RIGHT']; if (best.st < g.station) return ['LEFT']; }
      return [];
    },
  },
  diver: {
    act(g, a) {
      const d = { UP: 'up', DOWN: 'down', LEFT: 'left', RIGHT: 'right' }[a];
      if (d) g.moveDiver(d);
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.triggerGrabPearl(); }
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.diverSlotId, g.diverFacing, g.grabTimer, g.bagPearls, g.oxygen, g.oxygenDrainCounter,
        g.clamState, g.clamCycleTick, g.tentacles.map(t => [t.len, t.dir]), g.depositFlashTimer, g.captureFlashTimer,
        g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer, g.tickAccumulator,
        g.tickCount, g.demoStep, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (f % 9 !== 0 || g.captureFlashTimer > 0 || rnd() < err) return [];
      const S = g.__X.DIVER_SLOTS, cur = g.diverSlotId, here = S[cur];
      const goHome = g.bagPearls >= 3 || g.oxygen <= 2;
      const target = goHome ? 'T0_0' : 'B1_2';
      if (cur === 'B1_2' && !goHome) {
        if (g.clamState === 'OPEN_PEARL' || g.clamState === 'WARNING') return ['ACTION'];
        return [];
      }
      // BFS to target, remembering the first step taken
      const seen = new Set([cur]), q = [[cur, null, null]];
      let found = null;
      while (q.length && !found) {
        const [n, fd, fn] = q.shift();
        for (const d of ['up', 'down', 'left', 'right']) {
          const m = S[n][d]; if (!m || seen.has(m) || S[m].tentacleZone) continue; seen.add(m);
          const e = [m, fd || d, fn || m];
          if (m === target) { found = e; break; }
          q.push(e);
        }
      }
      if (!found) return [];
      const nd = found[1], ns = S[found[2]];
      if (ns.tentacleZone && g.tentacles[ns.tentacleZone[0]].len >= ns.tentacleZone[1] - 1) return [];
      return [{ up: 'UP', down: 'DOWN', left: 'LEFT', right: 'RIGHT' }[nd]];
    },
  },
  astro: {
    act(g, a) {
      if (a === 'LEFT') g.moveAstro(-1);
      else if (a === 'RIGHT') g.moveAstro(1);
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.triggerMagnet(); }
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.station, g.bag, g.magnetTimer, g.recycleFlashTimer, g.items.map(i => [i.lane, i.y, i.type]),
        g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer, g.tickAccumulator,
        g.tickCount, g.spawnCooldown, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (f % 6 !== 0 || rnd() < err) return [];
      // deliver when bag is useful, else go to the lane of the lowest non-meteor item and pull it
      if (g.bag >= 3 || (g.bag > 0 && !g.items.some(i => i.type !== 'METEOR'))) return g.station > 0 ? ['LEFT'] : ['ACTION'];
      let t = null; for (const i of g.items) if (i.type !== 'METEOR' && (!t || i.y > t.y)) t = i;
      if (!t) return [];
      if (g.station !== t.lane) return [t.lane > g.station ? 'RIGHT' : 'LEFT'];
      return t.y >= 2 ? ['ACTION'] : [];
    },
  },
  fortress: {
    act(g, a) {
      if (a === 'LEFT') g.moveShip(-1);
      else if (a === 'RIGHT') g.moveShip(1);
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.fireLaser(); }
      else if (a === 'ACTION2') g.activateShield();
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.wave, g.misses, g.shipX, g.shieldTimer, g.shieldCooldown, g.fireCooldownMs, [...g.bossCores],
        [...g.bunkers], g.playerLasers.map(l => [l.x, l.y, l.superReflected ? 1 : 0]), g.enemyBolts.map(b => [b.x, b.y]),
        g.ufos.map(u => [u.x, u.y]), g.waveClearTimer, g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer,
        g.maxFinaleTimer, g.aclFlashTimer, g.tickAccumulator, g.tickCount, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (f % 5 !== 0 || rnd() < err) return [];
      const bolt = g.enemyBolts.find(b => b.y >= 1);
      if (bolt) { if (bolt.x !== g.shipX) return [bolt.x > g.shipX ? 'RIGHT' : 'LEFT']; if (bolt.y >= 2) return ['ACTION2']; return []; }
      const tgt = [1, 2, 3].find(c => g.bossCores[c - 1] > 0) || 2;
      if (g.shipX !== tgt) return [tgt > g.shipX ? 'RIGHT' : 'LEFT'];
      return ['ACTION'];
    },
  },
  maze: {
    act(g, a) {
      const d = { UP: [0, -1], DOWN: [0, 1], LEFT: [-1, 0], RIGHT: [1, 0] }[a];
      if (d) g.moveExplorer(d[0], d[1]);
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.triggerTrap(); }
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.misses, g.playerFloor, g.playerX, g.facing, g.keys.map(k => k ? 1 : 0),
        g.ghosts.map(x => [x.floor, x.x, x.dir, x.stunnedTicks]), g.gateTimer, g.trapCooldownTicks, g.chestFlashTimer,
        g.bonusFlashTimer, g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer, g.tickAccumulator,
        g.tickCount, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (f % 7 !== 0 || rnd() < err) return [];
      const inCenter = g.ghosts.some(x => x.stunnedTicks <= 0 && x.floor === g.playerFloor && (x.x === 1 || x.x === 2));
      if (inCenter) return ['ACTION'];
      const goto = (fl, x) => g.playerFloor !== fl ? [fl === 0 ? 'UP' : 'DOWN'] : (g.playerX !== x ? [x > g.playerX ? 'RIGHT' : 'LEFT'] : []);
      // stairs exist only at x 0,1,3: walk to a stair column first when floors differ
      const route = (fl, x) => {
        if (g.playerFloor === fl) return goto(fl, x);
        if ([0, 1, 3].includes(g.playerX)) return goto(fl, x);
        return [g.playerX < 3 ? 'RIGHT' : 'LEFT'];
      };
      if (g.keys[0]) return route(0, 3);
      if (g.keys[1]) return route(1, 0);
      if (g.keys[2]) return route(1, 3);
      return route(0, 2);
    },
  },
  boxing: {
    act(g, a) {
      if (a === 'LEFT') g.setStance('LEFT');
      else if (a === 'RIGHT') g.setStance('RIGHT');
      else if (a === 'DOWN') g.setStance('GUARD');
      else if (a === 'ACTION') { if (idle(g)) g.startGame(g.lastPlayMode); else g.throwJab(); }
      else if (a === 'ACTION2') g.throwUppercut();
      else if (!common(g, a)) throw new Error('unknown action ' + a);
    },
    snap(g) {
      return [g.mode, g.score, g.level, g.round, g.misses, g.playerStance, g.playerEnergy, g.jabSide, g.jabTimer, g.upperTimer,
        g.punchCooldownMs, g.bossHp, g.bossMaxHp, g.bossState, g.bossStateTicks, g.idleHitsTaken, g.koFlashTimer, g.bonusFlashTimer,
        g.levelUpFlashTimer, g.newRecordFlashTimer, g.maxFinaleTimer, g.aclFlashTimer, g.tickAccumulator, g.tickCount, g.demoTimer, g.highScore];
    },
    bot(g, rnd, err, f) {
      if (!((g.mode === 'GAME_A' || g.mode === 'GAME_B') && (err < 0.3 || f % 400 < 90))) return [];
      if (f % 4 !== 0 || rnd() < err) return [];
      const s = g.bossState;
      if (s === 'WINDUP_L') return g.playerStance !== 'RIGHT' ? ['RIGHT'] : [];
      if (s === 'WINDUP_R') return g.playerStance !== 'LEFT' ? ['LEFT'] : [];
      if (s === 'WINDUP_BEAM') return g.playerStance !== 'GUARD' ? ['DOWN'] : [];
      if (s === 'STUNNED' || s === 'IDLE') return g.playerEnergy >= 4 ? ['ACTION2'] : ['ACTION'];
      return [];
    },
  },
};

function run(gameKey, scenario, { gen = false } = {}) {
  const A = ADAPT[gameKey];
  const { game, canvases, log, opsLogs, X, fireTimers, setClock, setFrame } = boot(gameKey);
  game.__X = X;
  const snaps = [], renders = [];
  const events = gen ? [] : scenario.events;
  const byFrame = new Map();
  if (!gen) for (const [f, a] of events) { if (!byFrame.has(f)) byFrame.set(f, []); byFrame.get(f).push(a); }
  const botRnd = lcg(777);
  const sizes = [[800, 525], [1200, 787]];
  let overSince = -1;
  for (let f = 0; f < scenario.frames; f++) {
    setFrame(f);
    let acts = [];
    if (gen) {
      for (const [sf, a] of scenario.script) if (sf === f) acts.push(a);
      const seg = scenario.segments.find(s => f >= s.from && f < s.to);
      if (seg) {
        if (game.mode === 'GAME_OVER' || game.mode === 'TIME') {
          if (overSince < 0) overSince = f;
          if (f - overSince > 40 && !acts.length) { acts.push(seg.mode); overSince = -1; }
        } else overSince = -1;
        if (!acts.length) acts = A.bot(game, botRnd, seg.err, f);
      }
      acts.forEach(a => events.push([f, a]));
    } else acts = byFrame.get(f) || [];
    acts.forEach(a => A.act(game, a));
    // update() ends with render(); the recording canvases capture those calls.
    const [w, h] = sizes[(f / scenario.renderEvery | 0) % sizes.length];
    canvases.forEach(c => { c.width = w; c.height = h; });
    opsLogs.forEach(o => { o.length = 0; });
    setClock(f * FRAME_MS);
    fireTimers(f * FRAME_MS);
    game.update(f * FRAME_MS);
    snaps.push([f, ...A.snap(game)]);
    const sample = f % scenario.renderEvery === 0 || (game.mode === 'GAME_OVER' && f % 7 === 0);
    if (sample) {
      const ops = [];
      opsLogs.forEach((o, k) => { if (k) ops.push(['--screen--']); ops.push(...JSON.parse(JSON.stringify(o))); });
      renders.push([f, w, h, ops]);
    }
  }
  return { events, snaps, log, renders };
}

const [cmd, gameKey, scenarioPath, outPath] = process.argv.slice(2);
if (cmd === 'gen') {
  const scenario = {
    frames: 42000, renderEvery: 53,
    script: [[60, 'GAME_A'], [6000, 'GAME_B'], [12000, 'ACL'], [12100, 'TIME'], [12300, 'TRAINING'], [14600, 'GAME_A']],
    segments: [
      { from: 60, to: 6000, mode: 'GAME_A', err: 0.4 },
      { from: 6000, to: 12000, mode: 'GAME_B', err: 0.15 },
      { from: 14600, to: 42000, mode: 'GAME_A', err: 0.0 },
    ],
  };
  const r = run(gameKey, scenario, { gen: true });
  fs.writeFileSync(scenarioPath, JSON.stringify({ frames: scenario.frames, renderEvery: scenario.renderEvery, events: r.events }));
  const last = r.snaps[r.snaps.length - 1];
  const maxScore = Math.max(...r.snaps.map(s => s[2]));
  console.log(`generated ${r.events.length} events, max score ${maxScore}, final mode ${last[1]}`);
} else if (cmd === 'trace') {
  const scenario = JSON.parse(fs.readFileSync(scenarioPath, 'utf8'));
  const r = run(gameKey, scenario);
  fs.writeFileSync(outPath, JSON.stringify({ snaps: r.snaps, log: r.log, renders: r.renders }));
  console.log(`trace: ${r.snaps.length} frames, ${r.log.length} log entries, ${r.renders.length} renders`);
} else {
  console.error('usage: gen|trace <game> <scenario> [out]');
  process.exit(1);
}
