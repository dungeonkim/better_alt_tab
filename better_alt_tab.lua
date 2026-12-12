-- better_alt_tab: Windows-style MRU Alt+Tab with workspace-grouped live preview overlay for Omarchy (Hyprland Lua).
--
-- Behavior:
-- 1. Quick Alt+Tab tap (release Alt before overlay_delay_ms, default 300ms):
--    Instantly switches to the previously active (MRU) window without showing any overlay.
-- 2. Hold Alt for 0.3s (300ms) after Alt+Tab:
--    Opens the workspace-grouped live preview overlay showing all workspaces,
--    live window previews arranged horizontally, current workspace/app markers,
--    and the selected window's title at top-center.
-- 3. While holding Alt:
--    - Tab / Shift+Tab: cycle forward / backward (MRU-first within current workspace, then across workspaces)
--    - Arrow keys (Left / Right / Up / Down): navigate spatially across previews & workspace rows
--    - Number keys (1-9, 0): jump directly to workspace 1-10
--    - Esc: cancel without switching
--    - Release Alt (or Enter / click preview): focus the selected window (or workspace) and close.
--
-- Usage in ~/.config/hypr/bindings.lua:
--   require("hypr.better_alt_tab").setup()

local M = {}

local SUBMAP_NAME = "better_alt_tab"

local function json_escape(str)
  local s = tostring(str or "")
  s = s:gsub("\\", "\\\\")
  s = s:gsub('"', '\\"')
  s = s:gsub("\b", "\\b")
  s = s:gsub("\f", "\\f")
  s = s:gsub("\n", "\\n")
  s = s:gsub("\r", "\\r")
  s = s:gsub("\t", "\\t")
  s = s:gsub("[%z\1-\31]", function(c)
    return string.format("\\u%04x", string.byte(c))
  end)
  return '"' .. s .. '"'
end

local function json_encode(val)
  local t = type(val)
  if val == nil then
    return "null"
  elseif t == "boolean" then
    return val and "true" or "false"
  elseif t == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "0"
    end
    if val == math.floor(val) then
      return string.format("%d", val)
    end
    return tostring(val)
  elseif t == "string" then
    return json_escape(val)
  elseif t == "table" then
    if val.__json_array then
      local out = {}
      for i = 1, #val do
        out[i] = json_encode(val[i])
      end
      return "[" .. table.concat(out, ",") .. "]"
    end
    local is_array = true
    local max_idx = 0
    for k, _ in pairs(val) do
      if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
        is_array = false
        break
      end
      if k > max_idx then
        max_idx = k
      end
    end
    if is_array and max_idx > 0 then
      local out = {}
      for i = 1, max_idx do
        out[i] = json_encode(val[i])
      end
      return "[" .. table.concat(out, ",") .. "]"
    else
      local out = {}
      for k, v in pairs(val) do
        if k ~= "__json_array" then
          table.insert(out, json_escape(tostring(k)) .. ":" .. json_encode(v))
        end
      end
      return "{" .. table.concat(out, ",") .. "}"
    end
  end
  return "null"
end

local function json_array(t)
  t = t or {}
  t.__json_array = true
  return t
end

local function norm_addr(addr)
  if not addr then
    return ""
  end
  local s = tostring(addr):lower():gsub("^0x", ""):gsub("^0+", "")
  return s
end

local function extract_size(size)
  if type(size) ~= "table" then
    return 0, 0
  end
  local w = size[1] or size.x or size.w or size.width or 0
  local h = size[2] or size.y or size.h or size.height or 0
  return tonumber(w) or 0, tonumber(h) or 0
end

local function extract_pos(at)
  if type(at) ~= "table" then
    return 0, 0
  end
  local x = at[1] or at.x or 0
  local y = at[2] or at.y or 0
  return tonumber(x) or 0, tonumber(y) or 0
end

local function get_normal_workspaces_sorted()
  local workspaces = {}
  for _, ws in ipairs(hl.get_workspaces()) do
    if ws.id and ws.id > 0 then
      table.insert(workspaces, ws)
    end
  end
  table.sort(workspaces, function(a, b)
    return a.id < b.id
  end)
  return workspaces
end

local function get_visible_workspace_windows(ws_id)
  local wins = {}
  for _, win in ipairs(hl.get_workspace_windows(tostring(ws_id))) do
    if win.mapped and not win.hidden then
      table.insert(wins, win)
    end
  end
  return wins
end

local function get_active_monitor_logical_size()
  local mon = hl.get_active_monitor()
  if not mon then
    return 1440, 900, ""
  end
  local scale = (mon.scale and mon.scale > 0) and mon.scale or 1
  local w = (mon.width and mon.width > 0) and math.floor(mon.width / scale) or 1440
  local h = (mon.height and mon.height > 0) and math.floor(mon.height / scale) or 900
  if (mon.transform or 0) % 2 == 1 then
    w, h = h, w
  end
  return w, h, mon.name or ""
end

-- Optional pre-omarchy hook for ~/.config/hypr/hyprland.lua (installed automatically
-- by install.sh before require("default.hypr.omarchy")) so the hyprbars titlebar
-- minimize ("−") button works even when Omarchy's stock dock is disabled.
-- Falls back to omarchy-hyprland-window-minimize if enable_minimize = false.
function M.patch_titlebar_minimize()
  local function wrap_hyprbars()
    if hl.plugin and hl.plugin.hyprbars and type(hl.plugin.hyprbars.add_button) == "function"
      and not hl.plugin.hyprbars._better_alt_tab_minimize_wrapped then
      local orig_add = hl.plugin.hyprbars.add_button
      hl.plugin.hyprbars._better_alt_tab_minimize_wrapped = true
      hl.plugin.hyprbars.add_button = function(spec)
        if type(spec) == "table" and spec.shape == "minimize" then
          spec.action = "hyprctl eval \"if _better_alt_tab_minimize then _better_alt_tab_minimize('%WINDOW%') else hl.exec_cmd('omarchy-hyprland-window-minimize %WINDOW%') end\""
        end
        return orig_add(spec)
      end
    end
  end

  wrap_hyprbars()
  if hl.plugin and type(hl.plugin.load) == "function" and not hl.plugin._better_alt_tab_load_wrapped then
    local orig_load = hl.plugin.load
    hl.plugin._better_alt_tab_load_wrapped = true
    hl.plugin.load = function(...)
      local res = orig_load(...)
      wrap_hyprbars()
      return res
    end
  end
end

function M.setup(opts)
  opts = opts or {}
  local next_key = opts.next_key or "ALT + TAB"
  local prev_key = opts.prev_key or "ALT + SHIFT + TAB"
  local enable_super_tab = opts.enable_super_tab ~= false
  local super_next_key = opts.super_next_key or "SUPER + TAB"
  local super_prev_key = opts.super_prev_key or "SUPER + SHIFT + TAB"
  local enable_edge_focus = opts.enable_edge_focus ~= false
  local edge_focus_left_key = opts.edge_focus_left_key or "SUPER + LEFT"
  local edge_focus_right_key = opts.edge_focus_right_key or "SUPER + RIGHT"
  local edge_focus_up_key = opts.edge_focus_up_key or "SUPER + UP"
  local edge_focus_down_key = opts.edge_focus_down_key or "SUPER + DOWN"
  local enable_edge_move = opts.enable_edge_move ~= false
  local edge_move_left_key = opts.edge_move_left_key or "SUPER + SHIFT + LEFT"
  local edge_move_right_key = opts.edge_move_right_key or "SUPER + SHIFT + RIGHT"
  local edge_move_up_key = opts.edge_move_up_key or "SUPER + SHIFT + UP"
  local edge_move_down_key = opts.edge_move_down_key or "SUPER + SHIFT + DOWN"
  local enable_minimize = opts.enable_minimize ~= false
  local minimize_key = opts.minimize_key or "SUPER + M"
  local unhide_key = opts.unhide_key or "SUPER + ALT + M"
  local poll_ms = opts.poll_ms or 30
  local overlay_delay_ms = opts.overlay_delay_ms ~= nil and opts.overlay_delay_ms or 300
  local keep_fullscreen_on_top = opts.keep_fullscreen_on_top ~= false
  local enable_overlay = opts.enable_overlay ~= false
  local overlay_plugin_id = opts.overlay_plugin_id or "dungeonkim.better-alt-tab"
  local card_width = opts.card_width or 232
  local card_height = opts.card_height or 156

  local runtime_dir = os.getenv("XDG_RUNTIME_DIR") or "/tmp"
  local state_file_path = runtime_dir .. "/better_alt_tab_state.json"
  local instance_id = string.format("%d-%d", os.time(), math.floor((os.clock() or 0) * 1000000))
  local state_seq = 0

  -- MRU history of window addresses (most recently active first).
  local mru_list = {}

  local function mru_push(addr)
    if not addr then
      return
    end
    for i = #mru_list, 1, -1 do
      if mru_list[i] == addr then
        table.remove(mru_list, i)
      end
    end
    table.insert(mru_list, 1, addr)
  end

  local function mru_remove(addr)
    if not addr then
      return
    end
    for i = #mru_list, 1, -1 do
      if mru_list[i] == addr then
        table.remove(mru_list, i)
      end
    end
  end

  local function mru_rank(addr)
    if not addr then
      return 999999
    end
    for i, a in ipairs(mru_list) do
      if a == addr then
        return i
      end
    end
    return 999999
  end

  -- Seed MRU history from Hyprland's existing focus_history_id so reloads keep history.
  do
    local existing = {}
    for _, win in ipairs(hl.get_windows()) do
      if win and win.address and win.mapped and not win.hidden then
        table.insert(existing, win)
      end
    end
    table.sort(existing, function(a, b)
      return (a.focus_history_id or 999999) < (b.focus_history_id or 999999)
    end)
    for i = #existing, 1, -1 do
      mru_push(existing[i].address)
    end
    local initial = hl.get_active_window()
    if initial and initial.address then
      mru_push(initial.address)
    end
  end

  -- Shared horizontal geometry & minimized-window state/helpers used by Alt+Tab,
  -- Super+Tab, edge focus/move, and dock-independent minimize/unhide.
  local MINIMIZED_WS = "special:minimized"
  local MIN_TAG_PREFIX = "omarchy-minimized-from-"
  local X_TAG_PREFIX = "better-alt-tab-x-"
  local Y_TAG_PREFIX = "better-alt-tab-y-"
  local SLOT_TAG_PREFIX = "better-alt-tab-slot-"
  local ANIM_TAG = "better-alt-tab-minimizing"

  local minimized_stack = {}
  local minimized_meta = {}
  local cached_geom = {}
  local last_hidden_toggle = nil
  local hidden_grace_seq = 0

  local function fmt_addr(addr)
    if not addr then return nil end
    local s = tostring(addr):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if s == "" then return nil end
    if not s:match("^0x") then s = "0x" .. s end
    return s
  end

  local function record_non_fs_geom(win)
    if not win or not win.address or not win.mapped then return end
    if (win.fullscreen or 0) ~= 0 then return end
    if win.workspace and tostring(win.workspace.name or "") == MINIMIZED_WS then return end
    local x, y = extract_pos(win.at)
    local w, h = extract_size(win.size)
    if w > 0 and h > 0 then
      cached_geom[fmt_addr(win.address)] = {
        x = x,
        y = y,
        w = w,
        h = h,
        cx = x + w / 2,
        cy = y + h / 2,
      }
    end
  end

  local function get_effective_rect(win)
    if not win then return 0, 0, 0, 0 end
    if (win.fullscreen or 0) == 0 then
      record_non_fs_geom(win)
      local x, y = extract_pos(win.at)
      local w, h = extract_size(win.size)
      return x, y, w, h
    end
    local saved = win.address and cached_geom[fmt_addr(win.address)] or nil
    if saved then
      return saved.x, saved.y, saved.w, saved.h
    end
    local x, y = extract_pos(win.at)
    local w, h = extract_size(win.size)
    return x, y, w, h
  end

  local function get_effective_top_left(win)
    local x, y = get_effective_rect(win)
    return x, y
  end

  -- Find the directly adjacent vertical neighbor ("u" above or "d" below) on the same workspace.
  -- Requires horizontal overlap (> 10px), picks the vertically closest adjacent window first,
  -- then largest horizontal overlap (leftmost tie-break).
  local function find_vertical_neighbor(active, wins, dir)
    if not active or not active.address then return nil end
    local ax, ay, aw, ah = get_effective_rect(active)
    local a_right = ax + aw
    local a_bottom = ay + ah
    local best = nil
    local best_gap = math.huge
    local best_overlap = -1
    local best_x = math.huge

    for _, other in ipairs(wins) do
      if other.address and other.address ~= active.address then
        local ox, oy, ow, oh = get_effective_rect(other)
        local o_right = ox + ow
        local o_bottom = oy + oh
        local overlap = math.min(a_right, o_right) - math.max(ax, ox)
        if overlap > 10 then
          local is_dir = false
          local gap = math.huge
          if dir == "d" and oy >= a_bottom - 24 and o_bottom > a_bottom + 10 then
            is_dir = true
            gap = math.max(0, oy - a_bottom)
          elseif dir == "u" and o_bottom <= ay + 24 and oy < ay - 10 then
            is_dir = true
            gap = math.max(0, ay - o_bottom)
          end

          if is_dir then
            local better = false
            if gap + 20 < best_gap then
              better = true
            elseif math.abs(gap - best_gap) <= 20 then
              if overlap > best_overlap + 10 then
                better = true
              elseif math.abs(overlap - best_overlap) <= 10 and ox < best_x then
                better = true
              end
            end
            if better then
              best = other
              best_gap = gap
              best_overlap = overlap
              best_x = ox
            end
          end
        end
      end
    end

    return best
  end

  local function is_scrolling_workspace(ws_id)
    if not ws_id or ws_id <= 0 then return false end
    local ws = hl.get_workspace(tostring(ws_id))
    return ws ~= nil and tostring(ws.tiled_layout or "") == "scrolling"
  end

  -- Reading-order comparator:
  -- - Scrolling workspaces: left-to-right columns (x ascending), then top-to-bottom (y ascending).
  -- - Tiled/dwindle workspaces: top-to-bottom by top edge y (12px row tolerance), then left-to-right by x.
  local function compare_reading_order(a, b, is_scrolling)
    local ax, ay = a.sort_x or a.x or 0, a.sort_y or a.y or 0
    local bx, by = b.sort_x or b.x or 0, b.sort_y or b.y or 0
    if is_scrolling then
      if math.abs(ax - bx) > 12 then
        return ax < bx
      end
      if math.abs(ay - by) > 12 then
        return ay < by
      end
    else
      if math.abs(ay - by) > 12 then
        return ay < by
      end
      if math.abs(ax - bx) > 12 then
        return ax < bx
      end
    end
    return norm_addr(a.address) < norm_addr(b.address)
  end

  local function sort_ws_windows_reading_order(wins, ws_id)
    local is_scrolling = is_scrolling_workspace(ws_id)
    local entries = {}
    for _, w in ipairs(wins) do
      local x, y = get_effective_top_left(w)
      table.insert(entries, { win = w, address = w.address, sort_x = x, sort_y = y })
    end
    table.sort(entries, function(a, b)
      return compare_reading_order(a, b, is_scrolling)
    end)
    return entries
  end

  -- Seed cached_geom for all currently non-fullscreen windows.
  for _, win in ipairs(hl.get_windows()) do
    record_non_fs_geom(win)
  end

  local function clear_hidden_toggle()
    last_hidden_toggle = nil
  end

  local function min_stack_remove(addr)
    local target = fmt_addr(addr)
    if not target then return end
    for i = #minimized_stack, 1, -1 do
      if minimized_stack[i].address == target then
        table.remove(minimized_stack, i)
      end
    end
    minimized_meta[target] = nil
    if last_hidden_toggle and last_hidden_toggle.address == target then
      last_hidden_toggle = nil
    end
  end

  local function min_stack_push(addr, ws_id, cx, cy, slot_idx, is_floating)
    local target = fmt_addr(addr)
    if not target then return end
    min_stack_remove(target)
    table.insert(minimized_stack, 1, { address = target, workspace_id = ws_id })
    minimized_meta[target] = {
      ws_id = ws_id,
      cx = cx,
      cy = cy,
      slot_idx = slot_idx,
      floating = is_floating == true,
    }
  end

  local function parse_minimized_from_tag(win)
    for _, tag in ipairs(win.tags or {}) do
      local clean = tostring(tag):gsub("%*$", "")
      local ws = clean:match("^omarchy%-minimized%-from%-(%d+)$")
      if ws then
        return tonumber(ws)
      end
    end
    return nil
  end

  local function parse_saved_x_tag(win)
    for _, tag in ipairs(win.tags or {}) do
      local clean = tostring(tag):gsub("%*$", "")
      local x = clean:match("^better%-alt%-tab%-x%-(%-?%d+)$")
      if x then
        return tonumber(x)
      end
    end
    return nil
  end

  local function parse_saved_y_tag(win)
    for _, tag in ipairs(win.tags or {}) do
      local clean = tostring(tag):gsub("%*$", "")
      local y = clean:match("^better%-alt%-tab%-y%-(%-?%d+)$")
      if y then
        return tonumber(y)
      end
    end
    return nil
  end

  local function parse_saved_slot_tag(win)
    for _, tag in ipairs(win.tags or {}) do
      local clean = tostring(tag):gsub("%*$", "")
      local s = clean:match("^better%-alt%-tab%-slot%-(%d+)$")
      if s then
        return tonumber(s)
      end
    end
    return nil
  end

  local function clear_minimized_tags(win)
    local target = "address:" .. win.address
    for _, tag in ipairs(win.tags or {}) do
      local clean = tostring(tag):gsub("%*$", "")
      if clean:match("^omarchy%-minimized%-from%-%d+$")
        or clean:match("^better%-alt%-tab%-x%-")
        or clean:match("^better%-alt%-tab%-y%-")
        or clean:match("^better%-alt%-tab%-slot%-%d+$") then
        hl.dispatch(hl.dsp.window.tag({ tag = "-" .. clean, window = target }))
      end
    end
  end

  local function find_any_window_by_addr(addr)
    local wanted = fmt_addr(addr)
    if not wanted then return nil end
    for _, w in ipairs(hl.get_windows()) do
      if fmt_addr(w.address) == wanted then
        return w
      end
    end
    return nil
  end

  local function is_window_minimized(win)
    if not win or not win.workspace then return false end
    return tostring(win.workspace.name or "") == MINIMIZED_WS
  end

  local function get_minimized_windows()
    local by_addr = {}
    local list = {}
    for _, w in ipairs(hl.get_workspace_windows(MINIMIZED_WS)) do
      if w.mapped and w.address then
        local na = fmt_addr(w.address)
        by_addr[na] = w
        table.insert(list, w)
      end
    end
    return list, by_addr
  end

  local function get_tiled_workspace_windows(ws_id)
    local out = {}
    for _, w in ipairs(hl.get_workspace_windows(tostring(ws_id))) do
      if w.mapped and not w.hidden and not w.floating and w.address then
        table.insert(out, w)
      end
    end
    return out
  end

  local function has_horizontal_neighbor(win, wins, dir)
    local wx = extract_pos(win.at)
    local ww = extract_size(win.size)
    local wcx = wx + ww / 2
    for _, other in ipairs(wins) do
      if other.address ~= win.address then
        local ox = extract_pos(other.at)
        local ow = extract_size(other.size)
        local ocx = ox + ow / 2
        if dir == "r" and ocx > wcx + 10 then
          return true
        elseif dir == "l" and ocx < wcx - 10 then
          return true
        end
      end
    end
    return false
  end

  local function notify_taskbar_refresh()
    hl.timer(function()
      hl.exec_cmd("omarchy-shell -q dungeonkim.workspace-taskbar refresh")
    end, { type = "oneshot", timeout = 50 })
  end

  local function unset_window_fullscreen(win)
    if not win or not win.address then return false end
    local fs = win.fullscreen or 0
    if fs == 1 then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = "address:" .. win.address }))
      return true
    elseif fs == 2 then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = "address:" .. win.address }))
      return true
    end
    return false
  end

  local function unset_workspace_fullscreen(ws_id)
    local changed = false
    for _, w in ipairs(hl.get_workspace_windows(tostring(ws_id))) do
      if w.mapped and not w.hidden and (w.fullscreen or 0) ~= 0 then
        if unset_window_fullscreen(w) then
          changed = true
        end
      end
    end
    return changed
  end

  -- Ripple-swap `moved_addr` step-by-step to `target_idx` (1 = start, -1 = end) in the
  -- workspace's reading order, preserving the exact relative order of all existing windows.
  local function ripple_window_to_index(moved_addr, ws_id, target_idx, steps_left, on_done)
    if steps_left <= 0 then
      if on_done then on_done() end
      return
    end
    if unset_workspace_fullscreen(ws_id) then
      hl.timer(function()
        ripple_window_to_index(moved_addr, ws_id, target_idx, steps_left, on_done)
      end, { type = "oneshot", timeout = 25 })
      return
    end
    local wins = get_tiled_workspace_windows(ws_id)
    local entries = sort_ws_windows_reading_order(wins, ws_id)
    local count = #entries
    if count <= 1 then
      if on_done then on_done() end
      return
    end
    local cur_idx = nil
    for i, e in ipairs(entries) do
      if e.address == moved_addr then
        cur_idx = i
        break
      end
    end
    if not cur_idx then
      if on_done then on_done() end
      return
    end

    local desired = (target_idx == -1) and count or math.max(1, math.min(count, target_idx))
    if cur_idx == desired then
      if on_done then on_done() end
      return
    end

    local neighbor_idx = (cur_idx > desired) and (cur_idx - 1) or (cur_idx + 1)
    local neighbor = entries[neighbor_idx]
    if not neighbor then
      if on_done then on_done() end
      return
    end

    hl.dispatch(hl.dsp.focus({ window = "address:" .. moved_addr }))
    hl.dispatch(hl.dsp.window.swap({ target = "address:" .. neighbor.address }))
    hl.timer(function()
      ripple_window_to_index(moved_addr, ws_id, target_idx, steps_left - 1, on_done)
    end, { type = "oneshot", timeout = 20 })
  end

  local function restore_minimized_window(win_or_addr, override_ws_id)
    local win = (type(win_or_addr) == "string") and find_any_window_by_addr(win_or_addr) or win_or_addr
    if not win or not win.address then
      return false
    end

    clear_hidden_toggle()

    local na = fmt_addr(win.address)
    local meta = minimized_meta[na]
    local active_ws = hl.get_active_workspace()
    local cur_ws_id = (active_ws and active_ws.id and active_ws.id > 0) and active_ws.id or 1

    local restore_ws = override_ws_id
      or parse_minimized_from_tag(win)
      or (meta and meta.ws_id)
      or cur_ws_id
    local slot_idx = (meta and meta.slot_idx) or parse_saved_slot_tag(win)
    local was_floating = win.floating == true or (meta and meta.floating == true)

    local target = "address:" .. win.address
    local moved_addr = win.address

    clear_minimized_tags(win)
    min_stack_remove(moved_addr)
    unset_workspace_fullscreen(restore_ws)

    -- Keep slide-bottom animation tag during unhide so the window rises smoothly
    -- up from the bottom taskbar, then clear the tag once the animation settles.
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ANIM_TAG, window = target }))

    -- Always use follow = false (movetoworkspacesilent) so moving a non-active window
    -- from special:minimized into the already-active workspace always succeeds in Hyprland.
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(restore_ws), follow = false, window = target }))
    if cur_ws_id ~= restore_ws then
      hl.dispatch(hl.dsp.focus({ workspace = tostring(restore_ws) }))
    end
    hl.dispatch(hl.dsp.focus({ window = target }))
    hl.dispatch(hl.dsp.window.bring_to_top())
    mru_push(moved_addr)

    hl.timer(function()
      local cur = find_any_window_by_addr(moved_addr)
      if cur and not is_window_minimized(cur) then
        hl.dispatch(hl.dsp.window.tag({ tag = "-" .. ANIM_TAG, window = "address:" .. cur.address }))
      end
    end, { type = "oneshot", timeout = 350 })

    if not was_floating and slot_idx and slot_idx >= 1 then
      hl.timer(function()
        local wins = get_tiled_workspace_windows(restore_ws)
        if #wins > 1 then
          ripple_window_to_index(moved_addr, restore_ws, slot_idx, #wins + 2, notify_taskbar_refresh)
        else
          notify_taskbar_refresh()
        end
      end, { type = "oneshot", timeout = 25 })
    else
      notify_taskbar_refresh()
    end
    return true
  end

  local function unhide_window(current_ws_only)
    local active_ws = hl.get_active_workspace()
    local cur_ws_id = (active_ws and active_ws.id and active_ws.id > 0) and active_ws.id or nil
    local list, by_addr = get_minimized_windows()
    if #list == 0 then
      return false
    end

    local chosen = nil
    local restore_ws = nil

    if cur_ws_id then
      for _, entry in ipairs(minimized_stack) do
        local w = by_addr[entry.address]
        if w and (entry.workspace_id == cur_ws_id or parse_minimized_from_tag(w) == cur_ws_id) then
          chosen = w
          restore_ws = cur_ws_id
          break
        end
      end
      if not chosen then
        for i = #list, 1, -1 do
          local w = list[i]
          if parse_minimized_from_tag(w) == cur_ws_id then
            chosen = w
            restore_ws = cur_ws_id
            break
          end
        end
      end
    end

    if not chosen and not current_ws_only then
      for _, entry in ipairs(minimized_stack) do
        local w = by_addr[entry.address]
        if w then
          chosen = w
          restore_ws = parse_minimized_from_tag(w) or entry.workspace_id or cur_ws_id or 1
          break
        end
      end
      if not chosen then
        chosen = list[#list]
        restore_ws = parse_minimized_from_tag(chosen) or cur_ws_id or 1
      end
    end

    if not chosen then
      return false
    end

    return restore_minimized_window(chosen, restore_ws)
  end

  local function minimize_window(addr)
    -- If triggered by SUPER+M (no explicit addr) immediately after hiding a window,
    -- toggle that same window back into view (even if another window exists on the workspace).
    if not addr and last_hidden_toggle then
      local active_ws = hl.get_active_workspace()
      local cur_ws_id = (active_ws and active_ws.id and active_ws.id > 0) and active_ws.id or nil
      local _, by_addr = get_minimized_windows()
      local toggle_win = by_addr[last_hidden_toggle.address]
      if toggle_win and (not cur_ws_id or cur_ws_id == last_hidden_toggle.ws_id) then
        restore_minimized_window(toggle_win, last_hidden_toggle.ws_id)
        return
      end
      clear_hidden_toggle()
    end

    local win = addr and find_any_window_by_addr(addr) or hl.get_active_window()
    if not win or not win.address or not win.workspace or not win.workspace.id or win.workspace.id <= 0 then
      if not addr then
        unhide_window(false)
      end
      return
    end

    local ws_id = win.workspace.id
    local target = "address:" .. win.address

    -- Measure top-left position & 1-based reading-order slot before hiding so taskbar, Alt+Tab,
    -- and unhide all preserve the window's exact position.
    local ex, ey = get_effective_top_left(win)
    local sx = math.floor(ex)
    local sy = math.floor(ey)
    local slot_idx = nil

    if not win.floating then
      local tiled = get_tiled_workspace_windows(ws_id)
      local entries = sort_ws_windows_reading_order(tiled, ws_id)
      for i, e in ipairs(entries) do
        if e.address == win.address then
          slot_idx = i
          break
        end
      end
    end

    if win.pinned then
      hl.dispatch(hl.dsp.window.pin({ window = target }))
    end

    clear_minimized_tags(win)
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ANIM_TAG, window = target }))
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. MIN_TAG_PREFIX .. tostring(ws_id), window = target }))
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. X_TAG_PREFIX .. tostring(sx), window = target }))
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. Y_TAG_PREFIX .. tostring(sy), window = target }))
    if slot_idx then
      hl.dispatch(hl.dsp.window.tag({ tag = "+" .. SLOT_TAG_PREFIX .. tostring(slot_idx), window = target }))
    end

    min_stack_push(win.address, ws_id, sx, sy, slot_idx, win.floating)

    hidden_grace_seq = hidden_grace_seq + 1
    local gseq = hidden_grace_seq
    last_hidden_toggle = {
      address = fmt_addr(win.address),
      ws_id = ws_id,
      grace = true,
      fallback_addr = nil,
    }
    hl.timer(function()
      if hidden_grace_seq == gseq and last_hidden_toggle then
        last_hidden_toggle.grace = false
        local cur = hl.get_active_window()
        last_hidden_toggle.fallback_addr = cur and cur.address or nil
      end
    end, { type = "oneshot", timeout = 250 })

    hl.dispatch(hl.dsp.window.move({ workspace = MINIMIZED_WS, follow = false, window = target }))
    hl.dispatch(hl.dsp.focus({ workspace = tostring(ws_id) }))
    notify_taskbar_refresh()
  end

  local session = {
    id = 0,
    active = false,
    overlay_visible = false,
    submap_entered = false,
    monitor_name = "",
    logical_width = 1440,
    logical_height = 900,
    effective_card_width = card_width,
    effective_card_height = card_height,
    origin_ws_id = 1,
    origin_addr = nil,
    selected_ws_id = 1,
    selected_addr = nil,
    -- Workspace groups sorted by ws_id ascending:
    -- { workspace_id, workspace_name, is_current, is_empty, is_ephemeral, windows = { win_info... } }
    groups = {},
    -- Visual rows of groups packed to fit logical_width:
    -- { width = px, groups = { group... }, items = { visual_item... } }
    rows = {},
    -- Flat visual items in left-to-right, top-to-bottom order:
    -- { row_idx, group_idx, ws_id, address, center_x, win_info }
    visual_items = {},
    -- MRU-first Tab cycle order (window infos only, starting from origin_win).
    cycle_order = {},
    -- Extra empty workspace target added via number key if that ws had no windows.
    ephemeral_ws_id = nil,
    -- Suppress external-focus cancellation briefly while closing a window inside the switcher.
    closing_grace = false,
    closing_grace_seq = 0,
  }

  local function is_alt_held()
    return hl.is_key_down("Alt_L") or hl.is_key_down("Alt_R")
  end

  local function is_super_held()
    return hl.is_key_down("Super_L") or hl.is_key_down("Super_R")
  end

  -- Validate key lookup on load.
  local _ = is_alt_held()
  local _ = is_super_held()

  local super_session = {
    active = false,
    items = {},
    idx = 1,
    expected_addr = nil,
  }

  local release_timer
  local super_release_timer
  local overlay_timer

  local function write_state_file(payload)
    local tmp_path = state_file_path .. ".tmp"
    local f = io.open(tmp_path, "w")
    if not f then
      return false
    end
    f:write(json_encode(payload))
    f:close()
    os.rename(tmp_path, state_file_path)
    return true
  end

  local function notify_overlay_sync()
    if not enable_overlay then
      return
    end
    hl.exec_cmd("omarchy-shell -q " .. overlay_plugin_id .. " sync")
  end

  local function hide_overlay()
    if not enable_overlay then
      return
    end
    state_seq = state_seq + 1
    write_state_file({
      instanceId = instance_id,
      seq = state_seq,
      visible = false,
    })
    hl.exec_cmd("omarchy-shell -q " .. overlay_plugin_id .. " hide")
  end

  local function find_window_info(addr)
    if not addr then
      return nil
    end
    local target_norm = norm_addr(addr)
    for _, grp in ipairs(session.groups) do
      for _, w in ipairs(grp.windows) do
        if w.address == addr or norm_addr(w.address) == target_norm then
          return w
        end
      end
    end
    return nil
  end

  local function pack_rows_at_size(cw, ch)
    local max_row_w = math.max(420, math.floor(session.logical_width * 0.88) - 48)
    local group_pad = 18
    local card_gap = 8
    local group_gap = 12
    local row_gap = 12
    local group_chrome_h = 32
    local max_cards_per_chunk = math.max(1, math.floor((max_row_w - group_pad + card_gap) / (cw + card_gap)))

    -- Expand oversized workspace groups into horizontal chunks if needed so they never overflow.
    local display_groups = {}
    for _, grp in ipairs(session.groups) do
      if #grp.windows == 0 then
        table.insert(display_groups, {
          workspace_id = grp.workspace_id,
          workspace_name = grp.workspace_name,
          is_current = grp.is_current,
          is_empty = true,
          windows = {},
        })
      elseif #grp.windows <= max_cards_per_chunk then
        table.insert(display_groups, {
          workspace_id = grp.workspace_id,
          workspace_name = grp.workspace_name,
          is_current = grp.is_current,
          is_empty = false,
          windows = grp.windows,
        })
      else
        local i = 1
        while i <= #grp.windows do
          local chunk = {}
          for j = i, math.min(#grp.windows, i + max_cards_per_chunk - 1) do
            table.insert(chunk, grp.windows[j])
          end
          table.insert(display_groups, {
            workspace_id = grp.workspace_id,
            workspace_name = grp.workspace_name,
            is_current = grp.is_current,
            is_empty = false,
            windows = chunk,
          })
          i = i + max_cards_per_chunk
        end
      end
    end

    local rows = {}
    local cur_row = { groups = {}, width = 0 }

    for _, dgrp in ipairs(display_groups) do
      local count = math.max(1, #dgrp.windows)
      local grp_w = group_pad + count * cw + math.max(0, count - 1) * card_gap
      if #cur_row.groups > 0 and (cur_row.width + group_gap + grp_w > max_row_w) then
        table.insert(rows, cur_row)
        cur_row = { groups = {}, width = 0 }
      end
      if #cur_row.groups > 0 then
        cur_row.width = cur_row.width + group_gap
      end
      dgrp.pixel_width = grp_w
      table.insert(cur_row.groups, dgrp)
      cur_row.width = cur_row.width + grp_w
    end
    if #cur_row.groups > 0 then
      table.insert(rows, cur_row)
    end

    -- Assign centered x-coordinates to every visual card for accurate Up/Down spatial navigation.
    local visual_items = {}
    for r_idx, row in ipairs(rows) do
      row.items = {}
      local x = -row.width / 2
      for g_idx, dgrp in ipairs(row.groups) do
        local inner_x = x + (group_pad / 2)
        if dgrp.is_empty then
          local item = {
            row_idx = r_idx,
            group_idx = g_idx,
            ws_id = dgrp.workspace_id,
            address = nil,
            center_x = inner_x + cw / 2,
            win_info = nil,
          }
          table.insert(row.items, item)
          table.insert(visual_items, item)
        else
          for w_idx, w in ipairs(dgrp.windows) do
            local item = {
              row_idx = r_idx,
              group_idx = g_idx,
              ws_id = dgrp.workspace_id,
              address = w.address,
              center_x = inner_x + (w_idx - 1) * (cw + card_gap) + cw / 2,
              win_info = w,
            }
            table.insert(row.items, item)
            table.insert(visual_items, item)
          end
        end
        x = x + dgrp.pixel_width + group_gap
      end
    end

    local total_h = (#rows > 0) and (#rows * (ch + group_chrome_h) + (#rows - 1) * row_gap) or 0
    return rows, visual_items, total_h
  end

  local function pack_rows()
    local avail_h = math.max(240, math.floor(session.logical_height * 0.70))
    local scales = { 1.0, 0.88, 0.78, 0.68, 0.60, 0.54 }
    local min_w = 128
    local min_h = 88

    local chosen_rows, chosen_items, chosen_w, chosen_h = {}, {}, card_width, card_height
    for _, scale in ipairs(scales) do
      local cw = math.max(min_w, math.floor(card_width * scale))
      local ch = math.max(min_h, math.floor(card_height * scale))
      local rows, items, total_h = pack_rows_at_size(cw, ch)
      chosen_rows, chosen_items, chosen_w, chosen_h = rows, items, cw, ch
      if total_h <= avail_h or (cw == min_w and ch == min_h) then
        break
      end
    end

    session.effective_card_width = chosen_w
    session.effective_card_height = chosen_h
    session.rows = chosen_rows
    session.visual_items = chosen_items
  end

  local function publish_overlay_state()
    if not enable_overlay or not session.active or not session.overlay_visible then
      return
    end

    local sel_win = find_window_info(session.selected_addr)
    local json_rows = json_array({})
    for _, row in ipairs(session.rows) do
      local json_groups = json_array({})
      for _, dgrp in ipairs(row.groups) do
        local json_wins = json_array({})
        for _, w in ipairs(dgrp.windows) do
          table.insert(json_wins, {
            address = w.address,
            class = w.class,
            initialClass = w.initial_class,
            title = w.title,
            workspaceId = w.workspace_id,
            width = w.width,
            height = w.height,
            isOrigin = (w.address == session.origin_addr),
            isSelected = (w.address == session.selected_addr),
            minimized = w.minimized == true,
            fullscreen = w.fullscreen,
            floating = w.floating,
          })
        end
        table.insert(json_groups, {
          workspaceId = dgrp.workspace_id,
          workspaceName = dgrp.workspace_name,
          isCurrent = dgrp.is_current,
          isSelected = (dgrp.workspace_id == session.selected_ws_id),
          isEmpty = dgrp.is_empty,
          windows = json_wins,
        })
      end
      table.insert(json_rows, { groups = json_groups })
    end

    local json_workspaces = json_array({})
    for _, grp in ipairs(session.groups) do
      table.insert(json_workspaces, {
        id = grp.workspace_id,
        name = grp.workspace_name,
        count = #grp.windows,
        isCurrent = grp.is_current,
        isSelected = (grp.workspace_id == session.selected_ws_id),
      })
    end

    state_seq = state_seq + 1
    write_state_file({
      instanceId = instance_id,
      seq = state_seq,
      visible = true,
      monitorName = session.monitor_name,
      originWorkspaceId = session.origin_ws_id,
      originAddress = session.origin_addr or "",
      selectedWorkspaceId = session.selected_ws_id or 0,
      selectedAddress = session.selected_addr or "",
      selectedTitle = sel_win and sel_win.title or "",
      selectedClass = sel_win and sel_win.class or "",
      cardWidth = session.effective_card_width or card_width,
      cardHeight = session.effective_card_height or card_height,
      rows = json_rows,
      workspaces = json_workspaces,
    })
    notify_overlay_sync()
  end

  local function enter_submap()
    if not session.submap_entered then
      session.submap_entered = true
      hl.dispatch(hl.dsp.submap(SUBMAP_NAME))
    end
  end

  local function exit_submap()
    if session.submap_entered or hl.get_current_submap() == SUBMAP_NAME then
      session.submap_entered = false
      hl.dispatch(hl.dsp.submap("reset"))
    end
  end

  local function stop_timers()
    if release_timer then
      release_timer:set_enabled(false)
    end
    if overlay_timer then
      overlay_timer:set_enabled(false)
    end
  end

  local function clear_session_state()
    stop_timers()
    local was_visible = session.overlay_visible
    session.active = false
    session.overlay_visible = false
    session.groups = {}
    session.rows = {}
    session.visual_items = {}
    session.cycle_order = {}
    session.selected_addr = nil
    session.selected_ws_id = 0
    session.origin_addr = nil
    session.ephemeral_ws_id = nil
    session.closing_grace = false
    exit_submap()
    if was_visible then
      hide_overlay()
    end
  end

  local function fs_mode_name(fs)
    if fs == 1 then return "maximized" end
    if fs == 2 then return "fullscreen" end
    return nil
  end

  local function focus_window_address(addr)
    if not addr or addr == "" then
      return false
    end
    -- Verify the window still exists before focusing.
    local target_win = nil
    for _, w in ipairs(hl.get_windows()) do
      if w.address == addr and w.mapped then
        target_win = w
        break
      end
    end
    if not target_win then
      return false
    end

    local cur = hl.get_active_window()
    local cur_ws_id = cur and cur.workspace and cur.workspace.id or nil
    local tgt_ws_id = target_win.workspace and target_win.workspace.id or nil
    local cur_fs = cur and (cur.fullscreen or 0) or 0
    local mode = fs_mode_name(cur_fs)

    -- If switching to another window on the SAME workspace while the current window
    -- is maximized or fullscreen, transfer that mode cleanly to the target window.
    if mode and cur and cur.address ~= target_win.address and cur_ws_id and cur_ws_id == tgt_ws_id then
      record_non_fs_geom(target_win)
      hl.dispatch(hl.dsp.window.fullscreen({ mode = mode, action = "unset", window = "address:" .. cur.address }))
      hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
      hl.dispatch(hl.dsp.window.bring_to_top())
      hl.dispatch(hl.dsp.window.fullscreen({ mode = mode, action = "set", window = "address:" .. addr }))
      return true
    end

    hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))

    local active = hl.get_active_window()
    if not active then
      return true
    end

    if keep_fullscreen_on_top and (active.fullscreen or 0) ~= 0 and active.workspace then
      for _, other in ipairs(hl.get_workspace_windows(active.workspace)) do
        if other.address ~= active.address and other.floating and not other.pinned and other.allowed_over_fullscreen then
          hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom", window = other }))
        end
      end
    end

    hl.dispatch(hl.dsp.window.bring_to_top())
    return true
  end

  local function commit_session()
    if not session.active then
      return
    end
    local target_addr = session.selected_addr
    local target_ws_id = session.selected_ws_id
    local origin_addr = session.origin_addr
    local target_info = find_window_info(target_addr)
    local target_is_min = target_info and target_info.minimized == true

    clear_session_state()
    clear_hidden_toggle()

    if target_addr and target_addr ~= "" then
      if target_is_min then
        restore_minimized_window(target_addr, target_ws_id)
      elseif target_addr ~= origin_addr then
        if focus_window_address(target_addr) then
          mru_push(target_addr)
        end
      else
        mru_push(target_addr)
      end
    elseif target_ws_id and target_ws_id > 0 then
      hl.dispatch(hl.dsp.focus({ workspace = tostring(target_ws_id) }))
    end
  end

  local function cancel_session()
    if not session.active then
      return
    end
    clear_session_state()
  end

  local function make_win_info(win, ws_id, is_minimized, saved_x, saved_y)
    local w, h = extract_size(win.size)
    local x, y = extract_pos(win.at)
    local sx, sy
    if is_minimized then
      sx = saved_x or x
      sy = saved_y or y
    else
      sx, sy = get_effective_top_left(win)
    end
    return {
      address = win.address,
      class = win.class or "",
      initial_class = win.initial_class or "",
      title = win.title or "",
      workspace_id = ws_id,
      width = w,
      height = h,
      x = x,
      y = y,
      sort_x = sx,
      sort_y = sy,
      minimized = is_minimized == true,
      focus_history_id = win.focus_history_id or 999999,
      fullscreen = (win.fullscreen or 0) ~= 0,
      floating = win.floating == true,
    }
  end

  local function remove_ephemeral_workspace()
    if not session.ephemeral_ws_id then
      return
    end
    for i = #session.groups, 1, -1 do
      if session.groups[i].is_ephemeral then
        table.remove(session.groups, i)
      end
    end
    session.ephemeral_ws_id = nil
    pack_rows()
  end

  local function ensure_ephemeral_workspace(ws_id)
    for _, grp in ipairs(session.groups) do
      if grp.workspace_id == ws_id then
        return grp
      end
    end
    remove_ephemeral_workspace()
    local new_grp = {
      workspace_id = ws_id,
      workspace_name = tostring(ws_id),
      is_current = (ws_id == session.origin_ws_id),
      is_empty = true,
      is_ephemeral = true,
      windows = {},
    }
    local inserted = false
    for i, grp in ipairs(session.groups) do
      if ws_id < grp.workspace_id then
        table.insert(session.groups, i, new_grp)
        inserted = true
        break
      end
    end
    if not inserted then
      table.insert(session.groups, new_grp)
    end
    session.ephemeral_ws_id = ws_id
    pack_rows()
    return new_grp
  end

  local function build_session(exclude_addr, include_minimized)
    if include_minimized == nil then
      include_minimized = true
    end
    local logical_w, logical_h, mon_name = get_active_monitor_logical_size()
    local active = hl.get_active_window()
    if active and exclude_addr and active.address == exclude_addr then
      active = nil
    end
    local active_ws = hl.get_active_workspace()

    local origin_ws_id = nil
    if active and active.workspace and active.workspace.id and active.workspace.id > 0 then
      origin_ws_id = active.workspace.id
    elseif active_ws and active_ws.id and active_ws.id > 0 then
      origin_ws_id = active_ws.id
    end

    local workspaces = get_normal_workspaces_sorted()
    local ws_by_id = {}
    for _, ws in ipairs(workspaces) do
      ws_by_id[ws.id] = ws
    end

    if not origin_ws_id then
      origin_ws_id = (#workspaces > 0) and workspaces[1].id or 1
    end

    local function ensure_ws_entry(ws_id)
      if ws_id and ws_id > 0 and not ws_by_id[ws_id] then
        local entry = { id = ws_id, name = tostring(ws_id) }
        ws_by_id[ws_id] = entry
        table.insert(workspaces, entry)
      end
    end

    ensure_ws_entry(origin_ws_id)

    -- Collect minimized windows grouped by their remembered workspace when requested (Alt+Tab).
    local minimized_by_ws = {}
    if include_minimized then
      local min_list = get_minimized_windows()
      for _, win in ipairs(min_list) do
        if not exclude_addr or win.address ~= exclude_addr then
          local na = fmt_addr(win.address)
          local meta = minimized_meta[na]
          local mws = parse_minimized_from_tag(win) or (meta and meta.ws_id) or origin_ws_id
          local saved_cx = parse_saved_x_tag(win) or (meta and meta.cx) or nil
          local saved_cy = parse_saved_y_tag(win) or (meta and meta.cy) or nil
          ensure_ws_entry(mws)
          minimized_by_ws[mws] = minimized_by_ws[mws] or {}
          table.insert(minimized_by_ws[mws], make_win_info(win, mws, true, saved_cx, saved_cy))
        end
      end
    end

    table.sort(workspaces, function(a, b)
      return a.id < b.id
    end)

    local origin_addr = (active and active.address and active.workspace and active.workspace.id and active.workspace.id > 0)
      and active.address or nil

    local groups = {}

    for _, ws in ipairs(workspaces) do
      local raw_wins = get_visible_workspace_windows(ws.id)
      local win_infos = {}
      for _, win in ipairs(raw_wins) do
        if not exclude_addr or win.address ~= exclude_addr then
          table.insert(win_infos, make_win_info(win, ws.id, false, nil))
        end
      end
      if minimized_by_ws[ws.id] then
        for _, mw in ipairs(minimized_by_ws[ws.id]) do
          table.insert(win_infos, mw)
        end
      end

      -- Sort windows within each workspace in reading order (scrolling: left->right;
      -- tiled/dwindle: top-to-bottom rows, left-to-right within each row), matching taskbar 1:1.
      local is_scrolling = is_scrolling_workspace(ws.id)
      table.sort(win_infos, function(a, b)
        return compare_reading_order(a, b, is_scrolling)
      end)

      if #win_infos > 0 or ws.id == origin_ws_id then
        table.insert(groups, {
          workspace_id = ws.id,
          workspace_name = (ws.name and ws.name ~= "") and tostring(ws.name) or tostring(ws.id),
          is_current = (ws.id == origin_ws_id),
          is_empty = (#win_infos == 0),
          is_ephemeral = false,
          windows = win_infos,
        })
      end
    end

    -- Build global MRU Tab cycle order:
    -- Index 1 = currently active window (origin),
    -- Index 2 = last active window across all workspaces (global MRU #2),
    -- Index 3..N = remaining windows ordered by most-recently-used first.
    local cycle_order = {}
    for _, grp in ipairs(groups) do
      for _, w in ipairs(grp.windows) do
        table.insert(cycle_order, w)
      end
    end
    table.sort(cycle_order, function(a, b)
      if a.address == origin_addr then
        return true
      end
      if b.address == origin_addr then
        return false
      end
      local ra, rb = mru_rank(a.address), mru_rank(b.address)
      if ra ~= rb then
        return ra < rb
      end
      if a.focus_history_id ~= b.focus_history_id then
        return a.focus_history_id < b.focus_history_id
      end
      if a.workspace_id ~= b.workspace_id then
        return a.workspace_id < b.workspace_id
      end
      if a.x ~= b.x then
        return a.x < b.x
      end
      return a.y < b.y
    end)

    session.monitor_name = mon_name
    session.logical_width = logical_w
    session.logical_height = logical_h
    session.origin_ws_id = origin_ws_id
    session.origin_addr = origin_addr
    session.groups = groups
    session.cycle_order = cycle_order
    session.ephemeral_ws_id = nil
    pack_rows()
  end

  local function show_overlay_now()
    if not session.active or not enable_overlay then
      return
    end
    if overlay_timer then
      overlay_timer:set_enabled(false)
    end
    if not session.overlay_visible then
      session.overlay_visible = true
    end
    publish_overlay_state()
  end

  local function find_cycle_index(addr)
    if not addr then
      return nil
    end
    for i, w in ipairs(session.cycle_order) do
      if w.address == addr then
        return i
      end
    end
    return nil
  end

  local function find_visual_index()
    for i, item in ipairs(session.visual_items) do
      if session.selected_addr and item.address == session.selected_addr then
        return i
      elseif (not session.selected_addr) and (not item.address) and item.ws_id == session.selected_ws_id then
        return i
      end
    end
    return 1
  end

  local function step_tab(dir)
    clear_hidden_toggle()
    if not session.active then
      build_session(nil, true)
      if #session.cycle_order == 0 then
        -- Even if no windows exist anywhere, allow opening overlay when holding Alt
        if #session.groups == 0 then
          return
        end
      end

      session.id = session.id + 1
      session.active = true
      session.overlay_visible = false
      enter_submap()

      if #session.cycle_order == 0 then
        session.selected_addr = nil
        session.selected_ws_id = session.origin_ws_id
      elseif #session.cycle_order == 1 then
        session.selected_addr = session.cycle_order[1].address
        session.selected_ws_id = session.cycle_order[1].workspace_id
      elseif dir == 1 then
        -- First Alt+Tab selects the last active (MRU) window.
        local has_origin = (session.origin_addr ~= nil and session.cycle_order[1].address == session.origin_addr)
        local target = session.cycle_order[has_origin and 2 or 1]
        session.selected_addr = target.address
        session.selected_ws_id = target.workspace_id
      else
        -- First Alt+Shift+Tab selects the immediately left (previous) app in visual order.
        local win_items = {}
        for _, item in ipairs(session.visual_items) do
          if item.address and item.win_info then
            table.insert(win_items, item.win_info)
          end
        end
        local origin_vidx = 1
        if session.origin_addr then
          for i, w in ipairs(win_items) do
            if w.address == session.origin_addr then
              origin_vidx = i
              break
            end
          end
        end
        local prev_vidx = ((origin_vidx - 2) % #win_items) + 1
        local target = win_items[prev_vidx]
        session.selected_addr = target.address
        session.selected_ws_id = target.workspace_id
      end

      if release_timer then
        release_timer:set_enabled(true)
      end
      if enable_overlay then
        if overlay_delay_ms <= 0 then
          show_overlay_now()
        else
          local sid = session.id
          if overlay_timer then
            overlay_timer:set_enabled(false)
          end
          overlay_timer = hl.timer(function()
            if not session.active or session.id ~= sid then
              return
            end
            if is_alt_held() then
              show_overlay_now()
            else
              commit_session()
            end
          end, { type = "oneshot", timeout = math.max(1, overlay_delay_ms) })
        end
      end
      return
    end

    -- Already in an active session: step through the visual window list (same as Alt+Right / Alt+Left).
    if #session.visual_items == 0 then
      return
    end

    local cur_idx = find_visual_index()
    local next_idx = ((cur_idx - 1 + dir) % #session.visual_items) + 1
    local next_item = session.visual_items[next_idx]
    if next_item then
      session.selected_addr = next_item.address
      session.selected_ws_id = next_item.ws_id
      if next_item.ws_id ~= session.ephemeral_ws_id then
        remove_ephemeral_workspace()
      end
    end

    if session.overlay_visible then
      publish_overlay_state()
    end
  end

  local function nav_arrow(direction)
    if not session.active then
      return
    end
    if #session.visual_items == 0 then
      return
    end

    local cur_idx = find_visual_index()
    local cur = session.visual_items[cur_idx]
    local next_item = cur

    if direction == "right" then
      local ni = (cur_idx % #session.visual_items) + 1
      next_item = session.visual_items[ni]
    elseif direction == "left" then
      local ni = ((cur_idx - 2) % #session.visual_items) + 1
      next_item = session.visual_items[ni]
    elseif direction == "down" or direction == "up" then
      local step = (direction == "down") and 1 or -1
      if #session.rows > 1 then
        local target_row_idx = ((cur.row_idx - 1 + step) % #session.rows) + 1
        local row_items = session.rows[target_row_idx].items
        local best = row_items[1]
        local best_dist = math.huge
        for _, cand in ipairs(row_items) do
          local dist = math.abs(cand.center_x - cur.center_x)
          if dist < best_dist then
            best_dist = dist
            best = cand
          end
        end
        next_item = best or cur
      else
        -- Single horizontal row: Up/Down jumps to previous/next workspace group.
        local group_count = #session.groups
        if group_count > 1 then
          local cur_g = 1
          for i, grp in ipairs(session.groups) do
            if grp.workspace_id == cur.ws_id then
              cur_g = i
              break
            end
          end
          local next_g = ((cur_g - 1 + step) % group_count) + 1
          local grp = session.groups[next_g]
          if #grp.windows > 0 then
            session.selected_addr = grp.windows[1].address
            session.selected_ws_id = grp.workspace_id
          else
            session.selected_addr = nil
            session.selected_ws_id = grp.workspace_id
          end
          show_overlay_now()
          return
        end
      end
    end

    if next_item then
      session.selected_addr = next_item.address
      session.selected_ws_id = next_item.ws_id
      if next_item.ws_id ~= session.ephemeral_ws_id then
        remove_ephemeral_workspace()
      end
    end

    show_overlay_now()
  end

  local function jump_workspace(ws_id)
    if not session.active then
      return
    end
    local target_grp = nil
    for _, grp in ipairs(session.groups) do
      if grp.workspace_id == ws_id then
        target_grp = grp
        break
      end
    end

    if target_grp and #target_grp.windows > 0 then
      remove_ephemeral_workspace()
      -- If already inside this workspace and it has multiple windows, cycle within it.
      local pick_idx = 1
      if session.selected_ws_id == ws_id and session.selected_addr then
        for i, w in ipairs(target_grp.windows) do
          if w.address == session.selected_addr then
            pick_idx = (i % #target_grp.windows) + 1
            break
          end
        end
      end
      local chosen = target_grp.windows[pick_idx]
      session.selected_addr = chosen.address
      session.selected_ws_id = chosen.workspace_id
    else
      -- Empty workspace: show it selected so releasing Alt switches directly to it.
      ensure_ephemeral_workspace(ws_id)
      session.selected_addr = nil
      session.selected_ws_id = ws_id
    end

    show_overlay_now()
  end

  local function close_window_by_address(addr)
    if not addr or addr == "" then
      return
    end
    local resolved = find_window_info(addr)
    local target_addr = resolved and resolved.address or addr

    if session.active then
      session.closing_grace = true
      session.closing_grace_seq = session.closing_grace_seq + 1
      local grace_seq = session.closing_grace_seq
      hl.timer(function()
        if session.closing_grace_seq == grace_seq then
          session.closing_grace = false
        end
      end, { type = "oneshot", timeout = 450 })
    end

    hl.dispatch(hl.dsp.window.close({ window = "address:" .. target_addr }))
  end

  local function close_selected_window()
    if not session.active then
      return
    end
    if not session.selected_addr or session.selected_addr == "" then
      return
    end
    show_overlay_now()
    close_window_by_address(session.selected_addr)
  end

  -- Timers
  release_timer = hl.timer(function()
    if not session.active then
      release_timer:set_enabled(false)
      return
    end
    if not is_alt_held() then
      commit_session()
    end
  end, { type = "repeat", timeout = poll_ms })
  release_timer:set_enabled(false)

  local function finish_super_session()
    if super_release_timer then
      super_release_timer:set_enabled(false)
    end
    if not super_session.active then
      return
    end
    local chosen = super_session.items[super_session.idx]
    super_session.active = false
    super_session.items = {}
    super_session.idx = 1
    super_session.expected_addr = nil

    local current = hl.get_active_window()
    if current and current.address then
      mru_push(current.address)
    elseif chosen and chosen.address then
      mru_push(chosen.address)
    end
  end

  super_release_timer = hl.timer(function()
    if not super_session.active then
      super_release_timer:set_enabled(false)
      return
    end
    if not is_super_held() then
      finish_super_session()
    end
  end, { type = "repeat", timeout = poll_ms })
  super_release_timer:set_enabled(false)

  local function step_super_tab(dir)
    clear_hidden_toggle()
    if session.active then
      cancel_session()
    end

    if not super_session.active then
      build_session(nil, false)
      local items = {}
      for _, item in ipairs(session.visual_items) do
        if item.address and item.win_info then
          table.insert(items, item.win_info)
        end
      end
      if #items == 0 then
        return
      end

      local pick_idx = 1
      if #items > 1 then
        if dir == 1 then
          -- First Super+Tab selects the last active (MRU) window.
          local has_origin = (session.origin_addr ~= nil and #session.cycle_order > 0 and session.cycle_order[1].address == session.origin_addr)
          local mru_target = has_origin and session.cycle_order[2] or session.cycle_order[1]
          if mru_target then
            for i, w in ipairs(items) do
              if w.address == mru_target.address then
                pick_idx = i
                break
              end
            end
          end
        else
          -- First Super+Shift+Tab steps backward from the current window in visual order.
          local origin_idx = 1
          if session.origin_addr then
            for i, w in ipairs(items) do
              if w.address == session.origin_addr then
                origin_idx = i
                break
              end
            end
          end
          pick_idx = ((origin_idx - 2) % #items) + 1
        end
      end

      super_session.active = true
      super_session.items = items
      super_session.idx = pick_idx
      if super_release_timer then
        super_release_timer:set_enabled(true)
      end

      local target = items[pick_idx]
      if target then
        super_session.expected_addr = target.address
        focus_window_address(target.address)
      end
      return
    end

    -- Subsequent Super+Tab / Super+Shift+Tab while holding Super:
    -- immediately step forward/backward along the visual window list.
    if #super_session.items == 0 then
      finish_super_session()
      return
    end

    super_session.idx = ((super_session.idx - 1 + dir) % #super_session.items) + 1
    local target = super_session.items[super_session.idx]
    if target then
      super_session.expected_addr = target.address
      focus_window_address(target.address)
    end
  end

  -- Global preview/test helper (opens overlay snapshot without requiring physical Alt hold).
  _G._better_alt_tab_preview = function(show)
    if show == false then
      clear_session_state()
      hide_overlay()
      return
    end
    build_session(nil, true)
    session.id = session.id + 1
    session.active = true
    session.overlay_visible = true
    if #session.cycle_order >= 2 then
      session.selected_addr = session.cycle_order[2].address
      session.selected_ws_id = session.cycle_order[2].workspace_id
    elseif #session.cycle_order == 1 then
      session.selected_addr = session.cycle_order[1].address
      session.selected_ws_id = session.cycle_order[1].workspace_id
    else
      session.selected_addr = nil
      session.selected_ws_id = session.origin_ws_id
    end
    publish_overlay_state()
  end

  -- Global callbacks invoked from Switcher.qml on mouse interaction.
  _G._better_alt_tab_commit_click = function(addr)
    if not session.active then
      local win = find_any_window_by_addr(addr)
      if win and is_window_minimized(win) then
        restore_minimized_window(win, nil)
      else
        focus_window_address(addr)
        mru_push(addr)
      end
      hide_overlay()
      return
    end
    local win_info = find_window_info(addr)
    if win_info then
      session.selected_addr = win_info.address
      session.selected_ws_id = win_info.workspace_id
    else
      session.selected_addr = addr
    end
    commit_session()
  end

  _G._better_alt_tab_commit_workspace = function(ws_id)
    local id = tonumber(ws_id)
    if not id or id <= 0 then
      return
    end
    if not session.active then
      hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
      hide_overlay()
      return
    end
    local grp = nil
    for _, g in ipairs(session.groups) do
      if g.workspace_id == id then
        grp = g
        break
      end
    end
    if grp and #grp.windows > 0 then
      session.selected_addr = grp.windows[1].address
      session.selected_ws_id = id
    else
      session.selected_addr = nil
      session.selected_ws_id = id
    end
    commit_session()
  end

  _G._better_alt_tab_hover_select = function(addr)
    if not session.active or not session.overlay_visible then
      return
    end
    local win_info = find_window_info(addr)
    if win_info and win_info.address ~= session.selected_addr then
      session.selected_addr = win_info.address
      session.selected_ws_id = win_info.workspace_id
      publish_overlay_state()
    end
  end

  _G._better_alt_tab_close_window = function(addr)
    close_window_by_address(addr)
  end

  _G._better_alt_tab_cancel = function()
    cancel_session()
  end

  -- Track window focus and lifecycle.
  hl.on("window.open", function(win)
    record_non_fs_geom(win)
    notify_taskbar_refresh()
  end)

  hl.on("window.fullscreen", function()
    notify_taskbar_refresh()
  end)

  hl.on("window.move_to_workspace", function()
    notify_taskbar_refresh()
  end)

  hl.on("window.active", function(win)
    if not win or not win.address then
      return
    end
    record_non_fs_geom(win)
    if last_hidden_toggle and not last_hidden_toggle.grace then
      if win.address ~= last_hidden_toggle.fallback_addr then
        clear_hidden_toggle()
      end
    end
    if super_session.active then
      if super_session.expected_addr and win.address == super_session.expected_addr then
        return
      end
      super_session.active = false
      super_session.items = {}
      super_session.idx = 1
      super_session.expected_addr = nil
      if super_release_timer then
        super_release_timer:set_enabled(false)
      end
    end
    if session.active then
      if session.closing_grace then
        mru_push(win.address)
        return
      end
      -- External focus change (e.g. clicking another window) ends session.
      cancel_session()
    end
    mru_push(win.address)
  end)

  hl.on("workspace.active", function(ws)
    if last_hidden_toggle and not last_hidden_toggle.grace then
      if not ws or ws.id ~= last_hidden_toggle.ws_id then
        clear_hidden_toggle()
      end
    end
  end)

  hl.on("window.close", function(win)
    if not win or not win.address then
      return
    end
    mru_remove(win.address)
    min_stack_remove(win.address)
    cached_geom[fmt_addr(win.address)] = nil
    notify_taskbar_refresh()
    if super_session.active then
      for i = #super_session.items, 1, -1 do
        if super_session.items[i].address == win.address then
          table.remove(super_session.items, i)
          if super_session.idx > #super_session.items then
            super_session.idx = math.max(1, #super_session.items)
          end
        end
      end
    end
    if session.active then
      -- Refresh layout cleanly if a window closed mid-session, keeping the same visual slot selected.
      local was_visible = session.overlay_visible
      local prev_sel = session.selected_addr
      local prev_ws = session.selected_ws_id
      local prev_visual_idx = find_visual_index()

      build_session(win.address, true)

      if prev_sel and prev_sel ~= win.address and find_window_info(prev_sel) then
        session.selected_addr = prev_sel
        session.selected_ws_id = prev_ws
      elseif #session.visual_items > 0 then
        local pick = session.visual_items[math.min(prev_visual_idx, #session.visual_items)]
        session.selected_addr = pick.address
        session.selected_ws_id = pick.ws_id
      else
        session.selected_addr = nil
        session.selected_ws_id = session.origin_ws_id
      end

      if was_visible then
        publish_overlay_state()
      end
    end
  end)

  -- Detect Alt / Super release immediately on keyboard event, and clear
  -- virtual hidden-window toggle if the user starts typing in another app.
  hl.on("input.keyboard.key", function(ev)
    if session.active and not is_alt_held() then
      commit_session()
    end
    if super_session.active and not is_super_held() then
      finish_super_session()
    end
    if last_hidden_toggle and not last_hidden_toggle.grace then
      local is_press = (type(ev) ~= "table") or (ev.state == 1 or ev.pressed == true or ev.down == true)
      if is_press and not (is_super_held() or hl.is_key_down("m") or hl.is_key_down("M")) then
        clear_hidden_toggle()
      end
    end
  end)

  -- Global triggers to start a session.
  o.rebind(next_key, "Focus on next window (MRU + live switcher)", function()
    step_tab(1)
  end, { repeating = true })

  o.rebind(prev_key, "Focus on previous window (MRU + live switcher)", function()
    step_tab(-1)
  end, { repeating = true })

  if enable_super_tab then
    o.rebind(super_next_key, "Instant focus next window (MRU + list order)", function()
      step_super_tab(1)
    end, { repeating = true })

    o.rebind(super_prev_key, "Instant focus previous window (reverse list order)", function()
      step_super_tab(-1)
    end, { repeating = true })
  end

  -- Submap active while Alt is held: handles Tab, Shift+Tab, Arrows, 1-9/0 workspaces, Esc, Enter.
  hl.define_submap(SUBMAP_NAME, function()
    hl.bind(next_key, function()
      step_tab(1)
    end, { repeating = true })

    hl.bind(prev_key, function()
      step_tab(-1)
    end, { repeating = true })

    hl.bind("ALT + Right", function() nav_arrow("right") end, { repeating = true })
    hl.bind("Right", function() nav_arrow("right") end, { repeating = true })
    hl.bind("ALT + Left", function() nav_arrow("left") end, { repeating = true })
    hl.bind("Left", function() nav_arrow("left") end, { repeating = true })
    hl.bind("ALT + Up", function() nav_arrow("up") end, { repeating = true })
    hl.bind("Up", function() nav_arrow("up") end, { repeating = true })
    hl.bind("ALT + Down", function() nav_arrow("down") end, { repeating = true })
    hl.bind("Down", function() nav_arrow("down") end, { repeating = true })

    -- Number keys 1..9, 0 (keycodes 10..19) jump directly to workspaces 1..10.
    for ws = 1, 10 do
      local keycode = "code:" .. tostring(ws + 9)
      hl.bind("ALT + " .. keycode, function()
        jump_workspace(ws)
      end)
      hl.bind(keycode, function()
        jump_workspace(ws)
      end)
    end

    hl.bind("ALT + W", function() close_selected_window() end)
    hl.bind("W", function() close_selected_window() end)
    hl.bind("ALT + Escape", function() cancel_session() end)
    hl.bind("Escape", function() cancel_session() end)
    hl.bind("ALT + Return", function() commit_session() end)
    hl.bind("Return", function() commit_session() end)
  end)

  -- Optional feature: edge-aware reading-order focus browsing across occupied workspaces.
  if enable_edge_focus then
    local function pick_target_workspace_window(wins, ws_id, edge)
      -- Preserve target workspace's own fullscreen/maximized state if it already has one.
      for _, w in ipairs(wins) do
        if (w.fullscreen or 0) ~= 0 then
          return w
        end
      end
      local entries = sort_ws_windows_reading_order(wins, ws_id)
      if #entries == 0 then
        return nil
      end
      return (edge == "left") and entries[1].win or entries[#entries].win
    end

    local function focus_or_next_workspace(dir)
      clear_hidden_toggle()
      local active = hl.get_active_window()
      local active_ws = hl.get_active_workspace()
      local active_mon = hl.get_active_monitor()
      local mon_name = active_mon and active_mon.name or nil

      local cur_ws_id = nil
      if active and active.workspace and active.workspace.id and active.workspace.id > 0 then
        cur_ws_id = active.workspace.id
      elseif active_ws and active_ws.id and active_ws.id > 0 then
        cur_ws_id = active_ws.id
      end

      if active and active.address and cur_ws_id then
        local cur_wins = get_visible_workspace_windows(cur_ws_id)
        local entries = sort_ws_windows_reading_order(cur_wins, cur_ws_id)
        local cur_idx = nil
        for i, e in ipairs(entries) do
          if e.address == active.address then
            cur_idx = i
            break
          end
        end
        if cur_idx then
          local next_idx = cur_idx + (dir == "r" and 1 or -1)
          if next_idx >= 1 and next_idx <= #entries then
            focus_window_address(entries[next_idx].address)
            return
          end
        end
      end

      local occupied = {}
      for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id and ws.id > 0 then
          local same_mon = (not mon_name) or (not ws.monitor) or (ws.monitor.name == mon_name)
          if same_mon then
            local wins = get_visible_workspace_windows(ws.id)
            if #wins > 0 then
              table.insert(occupied, { id = ws.id, wins = wins })
            end
          end
        end
      end

      if #occupied == 0 then
        return
      end

      table.sort(occupied, function(a, b)
        return a.id < b.id
      end)

      local target_entry = nil
      if dir == "r" then
        for _, entry in ipairs(occupied) do
          if not cur_ws_id or entry.id > cur_ws_id then
            target_entry = entry
            break
          end
        end
        target_entry = target_entry or occupied[1]
      else
        for i = #occupied, 1, -1 do
          local entry = occupied[i]
          if not cur_ws_id or entry.id < cur_ws_id then
            target_entry = entry
            break
          end
        end
        target_entry = target_entry or occupied[#occupied]
      end

      if not target_entry or (cur_ws_id and target_entry.id == cur_ws_id) then
        return
      end

      local target_win = pick_target_workspace_window(target_entry.wins, target_entry.id, dir == "r" and "left" or "right")
      if target_win then
        hl.dispatch(hl.dsp.focus({ window = "address:" .. target_win.address }))
        hl.dispatch(hl.dsp.window.bring_to_top())
      end
    end

    local function focus_vertical_neighbor(dir)
      clear_hidden_toggle()
      local active = hl.get_active_window()
      if not active or not active.address then return end
      local ws_id = active.workspace and active.workspace.id or nil
      if not ws_id or ws_id <= 0 then return end

      local cur_wins = get_visible_workspace_windows(ws_id)
      local neighbor = find_vertical_neighbor(active, cur_wins, dir)
      if neighbor then
        focus_window_address(neighbor.address)
      end
    end

    _G._better_alt_tab_edge_focus = focus_or_next_workspace
    _G._better_alt_tab_vertical_focus = focus_vertical_neighbor

    o.rebind(edge_focus_left_key, "Focus previous window or previous workspace", function()
      focus_or_next_workspace("l")
    end, { repeating = true })

    o.rebind(edge_focus_right_key, "Focus next window or next workspace", function()
      focus_or_next_workspace("r")
    end, { repeating = true })

    o.rebind(edge_focus_up_key, "Focus window directly above", function()
      focus_vertical_neighbor("u")
    end, { repeating = true })

    o.rebind(edge_focus_down_key, "Focus window directly below", function()
      focus_vertical_neighbor("d")
    end, { repeating = true })
  else
    _G._better_alt_tab_edge_focus = nil
    _G._better_alt_tab_vertical_focus = nil
  end

  -- Optional feature: reading-order swap within workspace & order-preserving cross-workspace move
  -- with 10 <-> 1 wraparound.
  if enable_edge_move then
    local function swap_or_move_workspace(dir)
      clear_hidden_toggle()
      local active = hl.get_active_window()
      if not active or not active.address or active.floating then
        hl.dispatch(hl.dsp.window.swap({ direction = dir }))
        return
      end
      local ws_id = active.workspace and active.workspace.id or nil
      if not ws_id or ws_id <= 0 then
        hl.dispatch(hl.dsp.window.swap({ direction = dir }))
        return
      end

      local tiled = get_tiled_workspace_windows(ws_id)
      local entries = sort_ws_windows_reading_order(tiled, ws_id)
      local cur_idx = nil
      for i, e in ipairs(entries) do
        if e.address == active.address then
          cur_idx = i
          break
        end
      end

      if cur_idx then
        local next_idx = cur_idx + (dir == "r" and 1 or -1)
        if next_idx >= 1 and next_idx <= #entries then
          local neighbor = entries[next_idx]
          if (active.fullscreen or 0) ~= 0 then
            unset_window_fullscreen(active)
          end
          hl.dispatch(hl.dsp.window.swap({ target = "address:" .. neighbor.address }))
          notify_taskbar_refresh()
          return
        end
      end

      -- At the start/end of the current workspace: move to prev/next workspace with 10 <-> 1 wrap.
      local block = math.floor((ws_id - 1) / 10)
      local slot = ((ws_id - 1) % 10) + 1
      local next_slot = (dir == "r") and ((slot % 10) + 1) or (((slot - 2) % 10) + 1)
      local target_ws_id = block * 10 + next_slot
      local existing_target = get_tiled_workspace_windows(target_ws_id)
      local moved_addr = active.address

      -- If moving into a non-empty workspace (or moving a maximized/fullscreen window into one),
      -- clear maximized/fullscreen on the target workspace and moved window so tiling & ripple-swap work.
      if #existing_target > 0 then
        unset_window_fullscreen(active)
        unset_workspace_fullscreen(target_ws_id)
      end

      hl.dispatch(hl.dsp.window.move({
        workspace = tostring(target_ws_id),
        follow = true,
        window = "address:" .. moved_addr,
      }))
      hl.dispatch(hl.dsp.focus({ window = "address:" .. moved_addr }))
      hl.dispatch(hl.dsp.window.bring_to_top())

      if #existing_target == 0 then
        notify_taskbar_refresh()
        return
      end

      -- Moving right -> insert at #1 (top-left); moving left -> insert at #last,
      -- ripple-swapping so all existing windows preserve their exact relative order.
      local target_idx = (dir == "r") and 1 or -1
      hl.timer(function()
        ripple_window_to_index(moved_addr, target_ws_id, target_idx, #existing_target + 3, notify_taskbar_refresh)
      end, { type = "oneshot", timeout = 30 })
    end

    local function swap_vertical_neighbor(dir)
      clear_hidden_toggle()
      local active = hl.get_active_window()
      if not active or not active.address or active.floating then
        return
      end
      local ws_id = active.workspace and active.workspace.id or nil
      if not ws_id or ws_id <= 0 then
        return
      end

      local tiled = get_tiled_workspace_windows(ws_id)
      local neighbor = find_vertical_neighbor(active, tiled, dir)
      if not neighbor then
        return
      end

      if (active.fullscreen or 0) ~= 0 then
        unset_window_fullscreen(active)
      end
      if (neighbor.fullscreen or 0) ~= 0 then
        unset_window_fullscreen(neighbor)
      end

      hl.dispatch(hl.dsp.window.swap({ target = "address:" .. neighbor.address }))
      notify_taskbar_refresh()
    end

    _G._better_alt_tab_edge_move = swap_or_move_workspace
    _G._better_alt_tab_vertical_swap = swap_vertical_neighbor

    o.rebind(edge_move_left_key, "Swap window left or move to previous workspace", function()
      swap_or_move_workspace("l")
    end)

    o.rebind(edge_move_right_key, "Swap window right or move to next workspace", function()
      swap_or_move_workspace("r")
    end)

    o.rebind(edge_move_up_key, "Swap with window directly above", function()
      swap_vertical_neighbor("u")
    end)

    o.rebind(edge_move_down_key, "Swap with window directly below", function()
      swap_vertical_neighbor("d")
    end)
  else
    _G._better_alt_tab_edge_move = nil
    _G._better_alt_tab_vertical_swap = nil
  end

  -- Optional feature: dock-independent hide/unhide (special:minimized + omarchy-minimized-from-<ws>).
  if enable_minimize then
    -- Keep every minimized window centered & full-size (no dwindle quadrant splitting)
    -- so hiding always slides cleanly down toward bottom-center and Alt+Tab previews stay sharp.
    hl.workspace_rule({
      workspace = MINIMIZED_WS,
      layout = "monocle",
    })

    -- Animate hiding/unhiding windows sliding down toward / up from the bottom taskbar.
    hl.window_rule({
      name = "better-alt-tab-minimize-anim",
      match = { tag = ANIM_TAG },
      animation = "slide bottom",
    })

    _G._better_alt_tab_minimize = minimize_window
    _G._better_alt_tab_unhide = function()
      return unhide_window(false)
    end
    _G._better_alt_tab_restore = restore_minimized_window

    o.rebind(minimize_key, "Minimize / restore window (toggle)", function()
      minimize_window(nil)
    end)

    if unhide_key and unhide_key ~= "" then
      o.bind(unhide_key, "Unhide last minimized window", function()
        unhide_window(false)
      end)
    end
  else
    _G._better_alt_tab_minimize = nil
    _G._better_alt_tab_unhide = nil
    _G._better_alt_tab_restore = nil
  end
end

return M
