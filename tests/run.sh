#!/usr/bin/env bash
# Runs the seed logic tests, then the engine integration test if the engine
# checkout is next to this repo. Needs luajit and the imported Crystal cache
# (CRYSTAL_CACHE overrides where it is looked for).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$here")"
engine="${GEN1RECOMP:-$repo/../gen1recomp}"

status=0
echo "== logic_test"
luajit "$here/logic_test.lua" || status=1

echo "== markers_test"
luajit "$here/markers_test.lua" || status=1

echo "== qol_test"
luajit "$here/qol_test.lua" || status=1

echo "== bridge_route_test"
luajit "$here/bridge_route_test.lua" || status=1

echo "== bridge_play_test"
luajit "$here/bridge_play_test.lua" || status=1

echo "== engine_hook_test"
if [ -f "$engine/src/mods/Loader.lua" ]; then
  (cd "$engine" && luajit "$here/engine_hook_test.lua") || status=1
  echo "== engine_scaling_test"
  (cd "$engine" && luajit "$here/engine_scaling_test.lua") || status=1
  echo "== engine_qol_test"
  (cd "$engine" && luajit "$here/engine_qol_test.lua") || status=1
  echo "== engine_takeover_test"
  (cd "$engine" && luajit "$here/engine_takeover_test.lua") || status=1
else
  echo "[skip] no engine checkout at $engine (set GEN1RECOMP)"
fi
exit $status
