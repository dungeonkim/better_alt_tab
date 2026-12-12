#!/usr/bin/env bash
set -euo pipefail

REPO_RAW_URL="https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_DIR="$CONFIG_HOME/hypr"
TARGET_LUA="$HYPR_DIR/better_alt_tab.lua"
HYPRLAND_LUA="$HYPR_DIR/hyprland.lua"
BINDINGS_LUA="$HYPR_DIR/bindings.lua"
REQUIRE_LINE='require("hypr.better_alt_tab").setup()'
TITLEBAR_HOOK_COMMENT='-- Allow hyprbars minimize button to use better_alt_tab hide/unhide when enabled'
TITLEBAR_HOOK_LINE='pcall(function() require("hypr.better_alt_tab").patch_titlebar_minimize() end)'

PLUGIN_ID="dungeonkim.better-alt-tab"
PLUGIN_DIR="$CONFIG_HOME/omarchy/plugins/$PLUGIN_ID"
PLUGIN_FILES=(
  "manifest.json"
  "Switcher.qml"
  "WindowPreviewCard.qml"
  "SwitcherModel.js"
  "i18n/en.json"
  "i18n/ko.json"
)

mkdir -p "$HYPR_DIR" "$PLUGIN_DIR/i18n"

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

# Install the Omarchy shell overlay plugin (real files, no symlinks).
for rel in "${PLUGIN_FILES[@]}"; do
  mkdir -p "$(dirname "$PLUGIN_DIR/$rel")"
  if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/plugin/$rel" ]]; then
    cp "$SCRIPT_DIR/plugin/$rel" "$PLUGIN_DIR/$rel"
  else
    curl -fsSL "$REPO_RAW_URL/plugin/$rel" -o "$PLUGIN_DIR/$rel"
  fi
done
echo "Installed Omarchy shell plugin at $PLUGIN_DIR"

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "$PLUGIN_DIR"
  echo "Validated plugin manifest."
fi

if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell -q shell rescanPlugins || true
  sleep 0.2
  if command -v omarchy >/dev/null 2>&1; then
    omarchy plugin enable "$PLUGIN_ID" >/dev/null 2>&1 || true
    omarchy restart shell >/dev/null 2>&1 || omarchy-shell -q shell reloadPlugins || true
  else
    omarchy-shell -q shell reloadPlugins || true
  fi
  echo "Enabled and reloaded Omarchy shell plugin ($PLUGIN_ID)."
fi

# Insert pre-omarchy titlebar minimize hook into hyprland.lua so the "−" button works even when stock dock is off.
if [[ -f "$HYPRLAND_LUA" ]] && ! grep -Fq 'patch_titlebar_minimize' "$HYPRLAND_LUA"; then
  if grep -Fq 'require("default.hypr.omarchy")' "$HYPRLAND_LUA"; then
    TMP_HYPR="$(mktemp)"
    awk -v comment="$TITLEBAR_HOOK_COMMENT" -v hook="$TITLEBAR_HOOK_LINE" '
      !done && index($0, "require(\"default.hypr.omarchy\")") {
        print comment
        print hook
        print ""
        done = 1
      }
      { print }
    ' "$HYPRLAND_LUA" > "$TMP_HYPR"
    mv "$TMP_HYPR" "$HYPRLAND_LUA"
    echo "Added titlebar minimize hook to $HYPRLAND_LUA"
  fi
fi

if [[ ! -f "$BINDINGS_LUA" ]]; then
  printf '%s\n' "$REQUIRE_LINE" > "$BINDINGS_LUA"
  echo "Created $BINDINGS_LUA with better_alt_tab setup"
elif ! grep -Fq 'require("hypr.better_alt_tab")' "$BINDINGS_LUA"; then
  printf '\n-- Windows-style MRU Alt+Tab with workspace-grouped live preview overlay\n%s\n' "$REQUIRE_LINE" >> "$BINDINGS_LUA"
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

echo "Done! Try Alt+Tab (0.3s hold for live preview), Super+Tab, Super+←/→, Super+Shift+←/→, and Super+M."
