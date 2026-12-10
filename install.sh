#!/usr/bin/env bash
set -euo pipefail

REPO_RAW_URL="https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
TARGET_LUA="$HYPR_DIR/better_alt_tab.lua"
BINDINGS_LUA="$HYPR_DIR/bindings.lua"
REQUIRE_LINE='require("hypr.better_alt_tab").setup()'

mkdir -p "$HYPR_DIR"

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/better_alt_tab.lua" ]]; then
  cp "$SCRIPT_DIR/better_alt_tab.lua" "$TARGET_LUA"
else
  curl -fsSL "$REPO_RAW_URL/better_alt_tab.lua" -o "$TARGET_LUA"
fi

echo "Installed $TARGET_LUA"

if [[ ! -f "$BINDINGS_LUA" ]]; then
  printf '%s\n' "$REQUIRE_LINE" > "$BINDINGS_LUA"
  echo "Created $BINDINGS_LUA with better_alt_tab setup"
elif ! grep -Fq 'require("hypr.better_alt_tab")' "$BINDINGS_LUA"; then
  printf '\n-- Windows-style MRU Alt+Tab with cross-workspace cycling\n%s\n' "$REQUIRE_LINE" >> "$BINDINGS_LUA"
  echo "Added better_alt_tab setup to $BINDINGS_LUA"
else
  echo "better_alt_tab is already configured in $BINDINGS_LUA"
fi

if command -v hyprctl >/dev/null 2>&1; then
  hyprctl reload >/dev/null 2>&1 || true
  ERRORS="$(hyprctl configerrors 2>/dev/null || true)"
  if [[ -n "${ERRORS//[$'\r\n ']/}" ]]; then
    echo "Warning: hyprctl configerrors reported:" >&2
    echo "$ERRORS" >&2
    exit 1
  fi
  echo "Reloaded Hyprland configuration cleanly."
fi

echo "Done! Try Alt+Tab and Alt+Shift+Tab."
