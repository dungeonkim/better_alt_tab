# better_alt_tab

Windows-style MRU `Alt + Tab` with a **workspace-grouped live window preview overlay**, instant `Super + Tab` switching, seamless cross-workspace arrow focus/move, and dock-independent minimize/unhide for [Omarchy](https://omarchy.org/) (Hyprland Lua + Quickshell).

![Better Alt+Tab live preview switcher](preview.png)

## Features & Behavior

All features below are **enabled by default** and can be individually toggled off in `setup({ ... })`.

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
4. **Instant `Super + Tab` / `Super + Shift + Tab` (no overlay)** (`enable_super_tab = true`):
   - Uses the same switching order as `Alt + Tab` (first press jumps to the last active MRU app, subsequent presses step forward/backward along the workspace window list), except focus switches **immediately on `Tab` key-down** without showing the overlay.
5. **Cross-workspace focus browsing (`Super + ← / →`)** (`enable_edge_focus = true`):
   - Moves focus within the current workspace when a neighbor exists; at the left/right edge (or on an empty workspace), jumps to the previous/next occupied workspace and focuses its rightmost/leftmost window so you can continuously browse all open windows.
6. **Cross-workspace tile swap & move (`Super + Shift + ← / →`)** (`enable_edge_move = true`):
   - Swaps the active tiled window left/right within the current workspace; when already at the left/right edge, moves the window to the previous/next workspace and settles it on the opposite edge tile (or moves directly into an empty workspace).
7. **Dock-independent Hide / Unhide (`Super + M`, `Super + Alt + M`, titlebar `−` button)** (`enable_minimize = true`):
   - Works even when Omarchy's stock dock is disabled, using Omarchy's standard `special:minimized` workspace and `omarchy-minimized-from-<ws>` tags (fully compatible with custom taskbars such as `workspace-taskbar` as well as Omarchy's dock).
   - `Super + M` or clicking the floating window titlebar `−` button hides the window; pressing `Super + M` on an empty workspace or `Super + Alt + M` anywhere unhides the most recently minimized window (preferring the current workspace).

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

  -- Cross-workspace edge focus browsing (Super + Left/Right)
  enable_edge_focus = true,                  -- set false to keep Omarchy's default in-workspace focus
  edge_focus_left_key = "SUPER + LEFT",
  edge_focus_right_key = "SUPER + RIGHT",

  -- Cross-workspace edge swap & move (Super + Shift + Left/Right)
  enable_edge_move = true,                   -- set false to keep Omarchy's default in-workspace swap
  edge_move_left_key = "SUPER + SHIFT + LEFT",
  edge_move_right_key = "SUPER + SHIFT + RIGHT",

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
