// node make_cases.js <trace.json> <outDir> : picks diverse frames, strips text ops, writes cases + chrome html
const fs = require('fs'), path = require('path');
const [tracePath, outDir] = process.argv.slice(2);
const t = JSON.parse(fs.readFileSync(tracePath, 'utf8'));
fs.mkdirSync(outDir, { recursive: true });
// choose frames: spread across the run plus ones in GAME_OVER / flashes
const modeAt = new Map(t.snaps.map(s => [s[0], s]));
const picks = [];
const want = (pred, n) => { let c = 0; for (const r of t.renders) { const s = modeAt.get(r[0]); if (pred(s) && !picks.includes(r)) { picks.push(r); if (++c >= n) break; } } };
want(s => s[1] === 'TIME', 2);
want(s => s[1] === 'GAME_A' && s[6].length >= 2, 3);
want(s => s[1] === 'GAME_OVER', 2);
want(s => s[1] === 'GAME_B' && s[2] > 500, 2);
want(s => s[1] === 'TRAINING', 1);
want(s => s[16] > 0 || s[15] > 0, 2); // ACL / max finale flash
const cases = picks.map((r, i) => ({ id: i, frame: r[0], w: r[1], h: r[2], ops: r[3].filter(o => o[0] !== 'fillText') }));
fs.writeFileSync(path.join(outDir, 'cases.json'), JSON.stringify(cases));
for (const c of cases) {
  const html = `<!doctype html><meta charset=utf8><body style="margin:0;background:#fff"><canvas id=c width=${c.w} height=${c.h} style="display:block"></canvas><script>
const ops=${JSON.stringify(c.ops)};const x=document.getElementById('c').getContext('2d');
for(const o of ops){const n=o[0];if(n==='set')x[o[1]]=o[2];else x[n](...o.slice(1));}
</script>`;
  fs.writeFileSync(path.join(outDir, `case${c.id}.html`), html);
}
console.log(cases.map(c => `#${c.id} f${c.frame} ${c.w}x${c.h} ops=${c.ops.length}`).join('\n'));
