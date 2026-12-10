#!/usr/bin/env bash
set -euo pipefail

HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
TARGET_LUA="$HYPR_DIR/better_alt_tab.lua"
BINDINGS_LUA="$HYPR_DIR/bindings.lua"

if [[ -f "$BINDINGS_LUA" ]]; then
  TMP_FILE="$(mktemp)"
  grep -Fv 'require("hypr.better_alt_tab")' "$BINDINGS_LUA" \
    | grep -Fv -- '-- Windows-style MRU Alt+Tab with cross-workspace cycling' \
    > "$TMP_FILE" || true
  mv "$TMP_FILE" "$BINDINGS_LUA"
  echo "Removed better_alt_tab entry from $BINDINGS_LUA"
fi

if [[ -f "$TARGET_LUA" ]]; then
  rm -f "$TARGET_LUA"
  echo "Removed $TARGET_LUA"
fi

if command -v hyprctl >/dev/null 2>&1; then
  hyprctl reload >/dev/null 2>&1 || true
  echo "Reloaded Hyprland configuration."
fi

echo "Uninstalled better_alt_tab."
