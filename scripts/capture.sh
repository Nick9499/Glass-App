#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/screenshots"
mkdir -p "$OUT"
QT_QPA_PLATFORM=offscreen "$ROOT/ui/build/glassmusic-ui" --mock --view now --screenshot "$OUT/now.png"
QT_QPA_PLATFORM=offscreen "$ROOT/ui/build/glassmusic-ui" --mock --view settings --screenshot "$OUT/settings.png"
QT_QPA_PLATFORM=offscreen "$ROOT/ui/build/glassmusic-ui" --mock --mini --screenshot "$OUT/mini.png"
echo "Saved captures to $OUT/{now,settings,mini}.png"
