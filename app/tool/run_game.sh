#!/bin/bash
# usage: tool/run_game.sh <game> [scratch-dir]   (run from app/)
set -e
G=$1; S=${2:-/private/tmp/claude-502/s/336117505503/scratchpad}
node tool/js_trace.js gen $G $S/${G}_scn.json
node tool/js_trace.js trace $G $S/${G}_scn.json $S/${G}_js.json
dart run tool/trace_dart.dart $G $S/${G}_scn.json $S/${G}_dart.json | tail -1
node tool/compare_traces.js $S/${G}_js.json $S/${G}_dart.json
node -e "const t=JSON.parse(require('fs').readFileSync('$S/${G}_js.json'));const c={};t.snaps.forEach(s=>c[s[1]]=(c[s[1]]||0)+1);console.log(JSON.stringify(c),'max score',Math.max(...t.snaps.map(s=>s[2])))"
