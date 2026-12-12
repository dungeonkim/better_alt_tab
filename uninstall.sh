#!/usr/bin/env bash
set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_DIR="$CONFIG_HOME/hypr"
TARGET_LUA="$HYPR_DIR/better_alt_tab.lua"
HYPRLAND_LUA="$HYPR_DIR/hyprland.lua"
BINDINGS_LUA="$HYPR_DIR/bindings.lua"
PLUGIN_ID="dungeonkim.better-alt-tab"
PLUGIN_DIR="$CONFIG_HOME/omarchy/plugins/$PLUGIN_ID"

if [[ -f "$HYPRLAND_LUA" ]]; then
  TMP_FILE="$(mktemp)"
  grep -Fv 'patch_titlebar_minimize' "$HYPRLAND_LUA" \
    | grep -Fv -- '-- Allow hyprbars minimize button to use better_alt_tab hide/unhide when enabled' \
    > "$TMP_FILE" || true
  mv "$TMP_FILE" "$HYPRLAND_LUA"
  echo "Removed titlebar minimize hook from $HYPRLAND_LUA"
fi

if [[ -f "$BINDINGS_LUA" ]]; then
  TMP_FILE="$(mktemp)"
  grep -Fv 'require("hypr.better_alt_tab")' "$BINDINGS_LUA" \
    | grep -Fv -- '-- Windows-style MRU Alt+Tab with cross-workspace cycling' \
    | grep -Fv -- '-- Windows-style MRU Alt+Tab with workspace-grouped live preview overlay' \
    > "$TMP_FILE" || true
  mv "$TMP_FILE" "$BINDINGS_LUA"
  echo "Removed better_alt_tab entry from $BINDINGS_LUA"
fi

if [[ -f "$TARGET_LUA" ]]; then
  rm -f "$TARGET_LUA"
  echo "Removed $TARGET_LUA"
fi

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
fi

if [[ -d "$PLUGIN_DIR" ]]; then
  rm -rf "$PLUGIN_DIR"
  echo "Removed $PLUGIN_DIR"
fi

if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell -q shell rescanPlugins || true
  omarchy-shell -q shell reloadPlugins || true
fi

rm -f "${XDG_RUNTIME_DIR:-/tmp}/better_alt_tab_state.json" "${XDG_RUNTIME_DIR:-/tmp}/better_alt_tab_state.json.tmp"

if command -v hyprctl >/dev/null 2>&1; then
  hyprctl reload >/dev/null 2>&1 || true
  echo "Reloaded Hyprland configuration."
fi

echo "Uninstalled better_alt_tab."
