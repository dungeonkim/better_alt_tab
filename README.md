# better_alt_tab

Windows-style MRU `Alt + Tab` with a **workspace-grouped live window preview overlay**, instant `Super + Tab` switching, seamless cross-workspace arrow focus/move, and dock-independent minimize/unhide for [Omarchy](https://omarchy.org/) (Hyprland Lua + Quickshell).

![Better Alt+Tab live preview switcher](preview.png)

## Features & Behavior

All features below are **enabled by default** and can be individually toggled off in `setup({ ... })`.

1. **Quick `Alt + Tab` tap (< 0.3s)**: Instantly switches to your **last active (MRU) window** across all workspaces without showing any overlay. Repeated quick taps toggle smoothly between your two most recent apps.
2. **Hold `Alt` for 0.3s after `Alt + Tab`**: Opens the centered switcher overlay:
   - **Workspace grouping**: Windows are grouped by workspace with the workspace number displayed in the top-left corner of each group.
   - **Horizontal live previews**: Real-time window content previews (`ScreencopyView`) are laid out horizontally inside each workspace group in **left-to-right screen order** (including minimized/hidden apps at their saved position, marked with a `− Hidden` badge and automatically unhidden when selected), with crisp app icon fallback and **automatic card scaling** when many windows are open.
   - **Selected app title**: Shown at the top-center of the overlay along with its app icon and workspace pill.
   - **Current workspace & current app indicators**: Highlights both your current workspace and starting app (`• Current`) alongside the active selection.
3. **Full keyboard & mouse navigation while holding `Alt`**:
   - `Tab` / `Shift + Tab`: First press selects the last active (MRU) window; subsequent presses move to the next / previous window in the list (same workspace first, then next workspace — matching `Alt + →` / `Alt + ←`).
   - `←` `→` `↑` `↓`: Navigate spatially across previews and workspace rows (or jump between workspace groups on a single row).
   - `1`–`9`, `0`: Jump directly to workspaces 1–10 (repeating the same number cycles windows inside that workspace; empty workspaces can also be selected).
   - `W` or click `✕` (top-right of any preview): Close the selected or clicked window while keeping the switcher open.
   - `Esc`: Cancel without switching.
   - Release `Alt` (or press `Enter` / click a preview card): Focus the selected window or workspace and close.
4. **Instant `Super + Tab` / `Super + Shift + Tab` (no overlay)** (`enable_super_tab = true`):
   - Uses the same switching order as `Alt + Tab` across **visible (non-hidden) windows only** (first press jumps to the last active MRU app, subsequent presses step forward/backward along the workspace window list), switching **immediately on `Tab` key-down** without showing the overlay.
5. **Reading-order & vertical focus browsing (`Super + ← / → / ↑ / ↓`)** (`enable_edge_focus = true`):
   - `Super + ← / →` follows reading order (top-to-bottom rows, left-to-right within each row; or left-to-right columns on `scrolling` workspaces), jumping to the previous/next occupied workspace at the edges and transferring maximized/fullscreen mode cleanly within a workspace.
   - `Super + ↑ / ↓` moves focus to the directly adjacent window above/below on the current workspace (also transferring maximized/fullscreen mode cleanly, without crossing workspaces).
6. **Order-preserving tile swap & cross-workspace move (`Super + Shift + ← / → / ↑ / ↓`)** (`enable_edge_move = true`):
   - `Super + Shift + ← / →` swaps with the next/previous window in reading order within the workspace; at the start/end, moves to the previous/next workspace (with `10 ↔ 1` wraparound) and ripple-inserts at `#1` or `#last` without disrupting existing windows' order (automatically exiting maximized/fullscreen on non-empty target workspaces).
   - `Super + Shift + ↑ / ↓` swaps with the directly adjacent window above/below on the current workspace and immediately refreshes the taskbar order.
7. **Dock-independent Hide / Unhide (`Super + M`, `Super + Alt + M`, titlebar `−` button)** (`enable_minimize = true`):
   - Works even when Omarchy's stock dock is disabled, using Omarchy's standard `special:minimized` workspace, `omarchy-minimized-from-<ws>` tags, and saved tile-slot tags (`better-alt-tab-x-*` / `better-alt-tab-slot-*`) so unhidden windows return to their **original left/right tile position**.
   - Pressing `Super + M` hides the active window; pressing `Super + M` again before switching focus or typing elsewhere immediately toggles that same window back into view (even when other windows are open on the same workspace). `Super + Alt + M` unhides the most recently minimized window at any time.

## Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/install.sh | bash
```

This installs:
- `~/.config/hypr/better_alt_tab.lua` (Hyprland Lua controller)
- `~/.config/omarchy/plugins/dungeonkim.better-alt-tab/` (Omarchy Quickshell live preview overlay)
- Adds `pcall(function() require("hypr.better_alt_tab").patch_titlebar_minimize() end)` before `require("default.hypr.omarchy")` in `~/.config/hypr/hyprland.lua`
- Adds `require("hypr.better_alt_tab").setup()` to `~/.config/hypr/bindings.lua`, enables the shell plugin, and reloads Hyprland.

## Options

All optional modules default to `true` and can be turned off individually:

```lua
require("hypr.better_alt_tab").setup({
  -- Alt+Tab live preview switcher
  next_key = "ALT + TAB",                    -- forward cycle keybind
  prev_key = "ALT + SHIFT + TAB",            -- reverse cycle keybind
  overlay_delay_ms = 300,                    -- delay (ms) while holding Alt before showing the overlay
  poll_ms = 30,                              -- modifier release fallback check interval (ms, active only during session)
  keep_fullscreen_on_top = true,             -- lower allowed_over_fullscreen floating windows when focusing a fullscreen window
  enable_overlay = true,                     -- set false for headless Alt+Tab without overlay
  card_width = 232,                          -- base preview card width (logical px, auto-scales down when many windows are open)
  card_height = 156,                         -- base preview card height (logical px)
  overlay_plugin_id = "dungeonkim.better-alt-tab",

  -- Instant Super+Tab switching (no overlay)
  enable_super_tab = true,                   -- set false to keep Omarchy's default Super+Tab (workspace cycle)
  super_next_key = "SUPER + TAB",
  super_prev_key = "SUPER + SHIFT + TAB",

  -- Cross-workspace reading-order & vertical focus (Super + Arrow keys)
  enable_edge_focus = true,                  -- set false to keep Omarchy's default focus bindings
  edge_focus_left_key = "SUPER + LEFT",
  edge_focus_right_key = "SUPER + RIGHT",
  edge_focus_up_key = "SUPER + UP",
  edge_focus_down_key = "SUPER + DOWN",

  -- Reading-order / vertical swap & cross-workspace move (Super + Shift + Arrow keys)
  enable_edge_move = true,                   -- set false to keep Omarchy's default swap bindings
  edge_move_left_key = "SUPER + SHIFT + LEFT",
  edge_move_right_key = "SUPER + SHIFT + RIGHT",
  edge_move_up_key = "SUPER + SHIFT + UP",
  edge_move_down_key = "SUPER + SHIFT + DOWN",

  -- Dock-independent minimize / unhide (Super + M, Super + Alt + M, titlebar "−")
  enable_minimize = true,                    -- set false to keep Omarchy's default dock-only minimize
  minimize_key = "SUPER + M",
  unhide_key = "SUPER + ALT + M",
})
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/dungeonkim/better_alt_tab/main/uninstall.sh | bash
```

## Requirements

- Omarchy OS (Hyprland with Lua configuration support & `omarchy-shell` Quickshell).
