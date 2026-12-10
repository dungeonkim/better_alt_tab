# better_alt_tab

Windows-style MRU `Alt + Tab` with seamless cross-workspace cycling for [Omarchy](https://omarchy.org/) (Hyprland Lua).

## Behavior

1. **First `Alt + Tab` (MRU within workspace)**: Selects the previously active window in the current workspace.
2. **Release `Alt` to reset**: Releasing `Alt` ends the cycle and updates MRU history, so tapping `Alt + Tab` repeatedly toggles between your two most recent windows without leaving the workspace.
3. **Hold `Alt` + keep pressing `Tab`**: Cycles through all remaining windows in the current workspace (without wrapping back to the starting window), then automatically moves to the first window of the next workspace and continues across all workspaces.
4. **Reverse direction**: `Alt + Shift + Tab` cycles backward (and steps back if pressed mid-cycle).

## Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/install.sh | bash
```

This installs `~/.config/hypr/better_alt_tab.lua`, adds `require("hypr.better_alt_tab").setup()` to `~/.config/hypr/bindings.lua`, and reloads Hyprland.

## Manual Install

1. Copy `better_alt_tab.lua` to `~/.config/hypr/better_alt_tab.lua`.
2. Add the following to `~/.config/hypr/bindings.lua`:
   ```lua
   require("hypr.better_alt_tab").setup()
   ```
3. Reload Hyprland:
   ```bash
   hyprctl reload && hyprctl configerrors
   ```

## Options

```lua
require("hypr.better_alt_tab").setup({
  next_key = "ALT + TAB",          -- forward cycle keybind
  prev_key = "ALT + SHIFT + TAB",  -- reverse cycle keybind
  poll_ms = 30,                    -- Alt release fallback check interval (ms, active only while cycling)
  keep_fullscreen_on_top = true,   -- lower allowed_over_fullscreen floating windows when focusing a fullscreen window
})
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/uninstall.sh | bash
```

## Requirements

- Omarchy OS (Hyprland with Lua configuration support: `hl.is_key_down`, `hl.timer`, `o.rebind`).
