// node make_cases_text.js <trace.json> <outDir> : generic frame picker, keeps text ops, loads embedded fonts in Chrome html
const fs = require('fs'), path = require('path');
const [tracePath, outDir] = process.argv.slice(2);
const fontDir = path.resolve(__dirname, '../../assets/fonts');
const t = JSON.parse(fs.readFileSync(tracePath, 'utf8'));
fs.mkdirSync(outDir, { recursive: true });
const modeAt = new Map(t.snaps.map(s => [s[0], s[1]]));
const picks = [];
const want = (mode, n) => { const rs = t.renders.filter(r => modeAt.get(r[0]) === mode && !picks.includes(r)); const step = Math.max(1, Math.floor(rs.length / n)); for (let i = 0, c = 0; i < rs.length && c < n; i += step, c++) picks.push(rs[i]); };
want('TIME', 1); want('GAME_A', 3); want('GAME_B', 2); want('GAME_OVER', 1); want('TRAINING', 1);
const cases = picks.map((r, i) => ({ id: i, frame: r[0], mode: modeAt.get(r[0]), w: r[1], h: r[2], ops: r[3] }));
fs.writeFileSync(path.join(outDir, 'cases.json'), JSON.stringify(cases));
for (const c of cases) {
  const html = `<!doctype html><meta charset=utf8><style>
@font-face{font-family:Orbitron;src:url(file://${fontDir}/Orbitron.ttf);font-weight:400 900}
@font-face{font-family:"Noto Sans TC";src:url(file://${fontDir}/NotoSansTC.ttf);font-weight:100 900}
</style><body style="margin:0;background:#fff"><canvas id=c width=${c.w} height=${c.h} style="display:block"></canvas><script>
const ops=${JSON.stringify(c.ops)};const x=document.getElementById('c').getContext('2d');
Promise.all([document.fonts.load('900 20px Orbitron'),document.fonts.load('700 20px "Noto Sans TC"','HIGH SCORE')]).then(()=>{
for(const o of ops){const n=o[0];if(n==='set')x[o[1]]=o[2];else x[n](...o.slice(1));}});
</script>`;
  fs.writeFileSync(path.join(outDir, `case${c.id}.html`), html);
}
console.log(cases.map(c => `#${c.id} f${c.frame} ${c.mode} ${c.w}x${c.h} ops=${c.ops.length}`).join('\n'));
