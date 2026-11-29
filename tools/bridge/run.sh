#!/usr/bin/env bash
# Launch gen1recomp with the map_randomizer bridge driver (docs/bridge.md).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

VERSION=crystal
IDENTITY=crystal-dev
PORT="${BRIDGE_PORT:-8765}"
SPEED=1
BACKGROUND=off
SEED=""
SCOPE=""
MODS=on
ENGINE="${GEN1RECOMP:-$(cd "$REPO/.." && pwd)/gen1recomp}"

usage() {
  cat <<'HELP'
usage: tools/bridge/run.sh [options]

Starts the real game with tools/bridge/driver.lua as POKEPORT_DRIVER. The
bridge serves newline-delimited JSON on 127.0.0.1:<port> (docs/bridge.md).
Under a driver Gen 2 skips the intro and boots straight into the world.

  --version V       game: crystal (default), gold, silver
  --identity I      LOVE save identity holding the imported cache (crystal-dev)
  --port N          bridge TCP port (default 8765, or $BRIDGE_PORT)
  --speed N         updates per rendered frame: 1 2 3 4 10 20 30 50 75 100 200 (1)
  --background on|off
                    on: hidden window, muted audio (POKEPORT_BACKGROUND=1). (off)
  --seed N          preset the mod option `seed` (0 = random) in the identity's
                    options.lua before launch; omitted = leave it as stored
  --scope full|johto
                    preset the mod option `scope` (full: to Red; johto: to
                    Lance, no Kanto or post-league areas). Omitted = as stored
  --mods on|off|keep
                    enable or disable map_randomizer for this version in
                    options.lua before launch (default on; keep = don't touch)
  --engine DIR      gen1recomp checkout (default ../gen1recomp, or $GEN1RECOMP)
  -h, --help        this text

The script execs love, so its PID is the game's PID. Kill it to stop the game.
HELP
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --identity) IDENTITY="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --speed) SPEED="$2"; shift 2 ;;
    --background) BACKGROUND="$2"; shift 2 ;;
    --seed) SEED="$2"; shift 2 ;;
    --scope) SCOPE="$2"; shift 2 ;;
    --mods) MODS="$2"; shift 2 ;;
    --engine) ENGINE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "run.sh: unknown option $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$PORT" in ''|*[!0-9]*) echo "run.sh: --port must be a number" >&2; exit 2 ;; esac
case "$SPEED" in ''|*[!0-9]*) echo "run.sh: --speed must be a whole number" >&2; exit 2 ;; esac
case "$BACKGROUND" in on) BG=1 ;; off) BG=0 ;; *) echo "run.sh: --background on|off" >&2; exit 2 ;; esac
case "$MODS" in on|off|keep) ;; *) echo "run.sh: --mods on|off|keep" >&2; exit 2 ;; esac
case "$SCOPE" in ''|full|johto) ;; *) echo "run.sh: --scope full|johto" >&2; exit 2 ;; esac
case "$SEED" in ''|*[!0-9]*) [ -z "$SEED" ] || { echo "run.sh: --seed must be a non-negative integer" >&2; exit 2; } ;; esac

[ -f "$ENGINE/main.lua" ] || { echo "run.sh: no gen1recomp checkout at $ENGINE (set --engine or GEN1RECOMP)" >&2; exit 1; }
command -v love >/dev/null || { echo "run.sh: love is not on PATH" >&2; exit 1; }
command -v luajit >/dev/null || { echo "run.sh: luajit is not on PATH" >&2; exit 1; }

# The same cache check the engine's tools/run_driver.sh makes. We don't
# reimport on a miss: that needs the player's ROM (see the README).
check="$(luajit "$ENGINE/tools/driver_preflight.lua" "$IDENTITY" "$VERSION" || true)"
if [ "${check%% *}" != "READY" ]; then
  echo "run.sh: $VERSION cache for identity $IDENTITY is not ready: $check" >&2
  echo "run.sh: import it with $ENGINE/tools/reimport.sh $VERSION --identity $IDENTITY --rom <rom>" >&2
  exit 1
fi

case "$(uname -s)" in
  Darwin) SAVE_ROOT="$HOME/Library/Application Support/LOVE" ;;
  MINGW*|MSYS*|CYGWIN*) SAVE_ROOT="${APPDATA:-$HOME/AppData/Roaming}/LOVE" ;;
  *) SAVE_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/love" ;;
esac
SAVE_DIR="$SAVE_ROOT/$IDENTITY"

if [ "$MODS" != keep ] || [ -n "$SEED" ] || [ -n "$SCOPE" ]; then
  mkdir -p "$SAVE_DIR"
  luajit "$HERE/preset.lua" "$ENGINE" "$SAVE_DIR/options.lua" "$VERSION" "$MODS" "$SEED" "$SCOPE"
fi

echo "run.sh: $VERSION [$IDENTITY] speed $SPEED background $BACKGROUND port $PORT"
cd "$ENGINE"
export POKEPORT_IDENTITY="$IDENTITY"
export POKEPORT_VERSION="$VERSION"
export POKEPORT_DRIVER="$HERE/driver.lua"
export POKEPORT_SPEED="$SPEED"
export POKEPORT_BACKGROUND="$BG"
export BRIDGE_PORT="$PORT"
exec love .
