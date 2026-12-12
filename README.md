# better_alt_tab

Windows-style MRU `Alt + Tab` with a **workspace-grouped live window preview overlay** for [Omarchy](https://omarchy.org/) (Hyprland Lua + Quickshell).

![Better Alt+Tab live preview switcher](preview.png)

## Features & Behavior

1. **Quick `Alt + Tab` tap (< 0.3s)**: Instantly switches to your **last active (MRU) window** across all workspaces without showing any overlay. Repeated quick taps toggle smoothly between your two most recent apps.
2. **Hold `Alt` for 0.3s after `Alt + Tab`**: Opens the centered switcher overlay:
   - **Workspace grouping**: Windows are grouped by workspace with the workspace number displayed in the top-left corner of each group.
   - **Horizontal live previews**: Real-time window content previews (`ScreencopyView`) are laid out horizontally inside each workspace group, with crisp app icon fallback and **automatic card scaling** when many windows are open so everything stays visible on one screen.
   - **Selected app title**: Shown at the top-center of the overlay along with its app icon and workspace pill.
   - **Current workspace & current app indicators**: Highlights both your current workspace and starting app (`• Current`) alongside the active selection.
3. **Full keyboard & mouse navigation while holding `Alt`**:
   - `Tab` / `Shift + Tab`: First press selects the last active (MRU) window; subsequent presses move to the next / previous window in the list (same workspace first, then next workspace — matching `Alt + →` / `Alt + ←`).
   - `←` `→` `↑` `↓`: Navigate spatially across previews and workspace rows (or jump between workspace groups on a single row).
   - `1`–`9`, `0`: Jump directly to workspaces 1–10 (repeating the same number cycles windows inside that workspace; empty workspaces can also be selected).
   - `W` or click `✕` (top-right of any preview): Close the selected or clicked window while keeping the switcher open.
   - `Esc`: Cancel without switching.
   - Release `Alt` (or press `Enter` / click a preview card): Focus the selected window or workspace and close.

4. **Instant `Super + Tab` / `Super + Shift + Tab` (no overlay)**:
   - Uses the exact same switching order as `Alt + Tab` (first press jumps to the last active MRU app, subsequent presses step forward/backward along the workspace window list), except focus switches **immediately on `Tab` key-down** without showing the overlay.

## Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/install.sh | bash
```

This installs:
- `~/.config/hypr/better_alt_tab.lua` (Hyprland Lua MRU & submap controller)
- `~/.config/omarchy/plugins/dungeonkim.better-alt-tab/` (Omarchy Quickshell live preview overlay)
- Adds `require("hypr.better_alt_tab").setup()` to `~/.config/hypr/bindings.lua`, enables the shell plugin, and reloads Hyprland.

## Options

```lua
require("hypr.better_alt_tab").setup({
  next_key = "ALT + TAB",                    -- forward cycle keybind
  prev_key = "ALT + SHIFT + TAB",            -- reverse cycle keybind
  enable_super_tab = true,                   -- also bind Super+Tab / Super+Shift+Tab for instant headless switching
  super_next_key = "SUPER + TAB",            -- instant forward keybind
  super_prev_key = "SUPER + SHIFT + TAB",    -- instant reverse keybind
  overlay_delay_ms = 300,                    -- delay (ms) while holding Alt before showing the overlay
  poll_ms = 30,                              -- Alt release fallback check interval (ms, active only during session)
  keep_fullscreen_on_top = true,             -- lower allowed_over_fullscreen floating windows when focusing a fullscreen window
  enable_overlay = true,                     -- set false for headless Alt+Tab without overlay
  card_width = 232,                          -- base preview card width (logical px, auto-scales down when many windows are open)
  card_height = 156,                         -- base preview card height (logical px)
  overlay_plugin_id = "dungeonkim.better-alt-tab",
})
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/uninstall.sh | bash
```

## Requirements

- Omarchy OS (Hyprland with Lua configuration support & `omarchy-shell` Quickshell).
