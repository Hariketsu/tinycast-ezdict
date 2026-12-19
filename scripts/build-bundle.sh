#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-debug}"
LINK_DEV="${LINK_DEV:-1}"

cd "$ROOT"
if [[ "$CONFIG" == "release" ]]; then
  swift build -c release
  BIN="$ROOT/.build/release/ezdict"
else
  swift build
  BIN="$ROOT/.build/debug/ezdict"
fi

BUNDLE="$ROOT/.build/ezdict.tcext"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources/assets"

cp "$BIN" "$BUNDLE/Contents/MacOS/ezdict"
chmod +x "$BUNDLE/Contents/MacOS/ezdict"

# Stamp "api": "1.0" into the packaged extension.json without mutating source.
python3 - "$ROOT/extension/extension.json" "$BUNDLE/Contents/Resources/extension.json" <<'PY'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
data = json.load(open(src, "r", encoding="utf-8"))
data["api"] = "1.0"
with open(dst, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY

if [[ -d "$ROOT/extension/assets" ]]; then
  cp -R "$ROOT/extension/assets/"* "$BUNDLE/Contents/Resources/assets/" 2>/dev/null || true
fi

if [[ "$LINK_DEV" == "1" ]]; then
  DEV_DIR="$HOME/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions"
  mkdir -p "$DEV_DIR"
  ln -sfn "$BUNDLE" "$DEV_DIR/ezdict.tcext"
  echo "Linked: $DEV_DIR/ezdict.tcext -> $BUNDLE"
else
  echo "Built: $BUNDLE"
fi
