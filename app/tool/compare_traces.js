#!/usr/bin/env node
// node tool/compare_traces.js js.json dart.json  -> exit 1 on first divergence
const fs = require('fs');
const [a, b] = process.argv.slice(2).map(p => JSON.parse(fs.readFileSync(p, 'utf8')));
function eq(x, y) {
  if (typeof x === 'number' && typeof y === 'number') return x === y || Math.abs(x - y) < 1e-9;
  if (Array.isArray(x) && Array.isArray(y)) return x.length === y.length && x.every((v, i) => eq(v, y[i]));
  if (x && y && typeof x === 'object' && typeof y === 'object') {
    const kx = Object.keys(x), ky = Object.keys(y);
    return kx.length === ky.length && kx.every(k => eq(x[k], y[k]));
  }
  return x === y;
}
let bad = 0;
function section(name, xs, ys) {
  if (xs.length !== ys.length) { console.log(`✗ ${name}: length js=${xs.length} dart=${ys.length}`); bad++; }
  const n = Math.min(xs.length, ys.length);
  for (let i = 0; i < n; i++) {
    if (!eq(xs[i], ys[i])) {
      console.log(`✗ ${name}: first divergence at index ${i}`);
      console.log('  js  :', JSON.stringify(xs[i]).slice(0, 600));
      console.log('  dart:', JSON.stringify(ys[i]).slice(0, 600));
      if (name === 'renders') {
        const jo = xs[i][3], dop = ys[i][3];
        for (let k = 0; k < Math.min(jo.length, dop.length); k++) if (!eq(jo[k], dop[k])) { console.log(`  op #${k}: js=${JSON.stringify(jo[k])} dart=${JSON.stringify(dop[k])}`); break; }
        console.log(`  op counts js=${jo.length} dart=${dop.length}`);
      }
      bad++; return;
    }
  }
  if (xs.length === ys.length) console.log(`✓ ${name}: ${xs.length} entries identical`);
}
section('snapshots', a.snaps, b.snaps);
section('audio+host log', a.log, b.log);
section('renders', a.renders, b.renders);
const ops = a.renders.reduce((s, r) => s + r[3].length, 0);
console.log(`(${ops} canvas calls compared)`);
process.exit(bad ? 1 : 0);
