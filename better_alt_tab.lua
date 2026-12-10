-- better_alt_tab: Windows-style MRU Alt+Tab with cross-workspace cycling for Omarchy (Hyprland Lua).
--
-- Behavior:
-- 1. First Alt+Tab selects the previously active (MRU) window in the current workspace.
-- 2. Releasing Alt resets the session and records the chosen window as MRU,
--    so repeated Alt+Tab (releasing Alt each time) toggles between the two most
--    recent windows without leaving the workspace.
-- 3. Holding Alt and pressing Tab cycles the remaining windows in the current
--    workspace first (without wrapping back to the starting window), then moves
--    to the first window of the next workspace and continues across all workspaces.
-- 4. Alt+Shift+Tab cycles in the reverse direction.
--
-- Usage in ~/.config/hypr/bindings.lua:
--   require("hypr.better_alt_tab").setup()

local M = {}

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

function M.setup(opts)
  opts = opts or {}
  local next_key = opts.next_key or "ALT + TAB"
  local prev_key = opts.prev_key or "ALT + SHIFT + TAB"
  local poll_ms = opts.poll_ms or 30
  local keep_fullscreen_on_top = opts.keep_fullscreen_on_top ~= false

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

  do
    local initial = hl.get_active_window()
    if initial and initial.address then
      mru_push(initial.address)
    end
  end

  local session = {
    active = false,
    base_dir = 1,
    order = {},
    idx = 1,
    expected_addr = nil,
  }

  local function is_alt_held()
    return hl.is_key_down("Alt_L") or hl.is_key_down("Alt_R")
  end

  -- Validate key lookup on load.
  local _ = is_alt_held()

  local release_timer

  local function reset_session()
    if release_timer then
      release_timer:set_enabled(false)
    end
    if not session.active then
      return
    end

    local chosen = session.order[session.idx]
    session.active = false
    session.order = {}
    session.idx = 1
    session.expected_addr = nil

    local current = hl.get_active_window()
    if current and current.address then
      mru_push(current.address)
    elseif chosen and chosen.address then
      mru_push(chosen.address)
    end
  end

  release_timer = hl.timer(function()
    if not session.active then
      release_timer:set_enabled(false)
      return
    end
    if not is_alt_held() then
      reset_session()
    end
  end, { type = "repeat", timeout = poll_ms })
  release_timer:set_enabled(false)

  hl.on("window.active", function(win)
    if not win or not win.address then
      return
    end
    if session.active then
      if session.expected_addr and win.address == session.expected_addr then
        return
      end
      -- Focus changed externally (e.g. mouse click), so end the session.
      session.active = false
      session.order = {}
      session.idx = 1
      session.expected_addr = nil
      if release_timer then
        release_timer:set_enabled(false)
      end
    end
    mru_push(win.address)
  end)

  hl.on("window.close", function(win)
    if win and win.address then
      mru_remove(win.address)
    end
  end)

  local function find_previous_in_workspace(active, cur_wins)
    local active_addr = active and active.address or nil
    local by_addr = {}
    for _, win in ipairs(cur_wins) do
      if win.address ~= active_addr then
        by_addr[win.address] = win
      end
    end

    for _, addr in ipairs(mru_list) do
      if by_addr[addr] then
        return by_addr[addr]
      end
    end

    -- Fallback to Hyprland's focus_history_id within the same workspace.
    local best = nil
    for _, win in ipairs(cur_wins) do
      if win.address ~= active_addr then
        if not best or (win.focus_history_id or 999999) < (best.focus_history_id or 999999) then
          best = win
        end
      end
    end
    return best
  end

  local function build_order(active, dir)
    local workspaces = get_normal_workspaces_sorted()
    if #workspaces == 0 then
      return {}
    end

    local active_ws_id = active and active.workspace and active.workspace.id or nil
    local start_ws_idx = 1
    if active_ws_id and active_ws_id > 0 then
      for i, ws in ipairs(workspaces) do
        if ws.id == active_ws_id then
          start_ws_idx = i
          break
        end
      end
    end

    local cur_wins = get_visible_workspace_windows(workspaces[start_ws_idx].id)
    local prev_win = find_previous_in_workspace(active, cur_wins)
    local anchor = prev_win or active

    local order = {}
    local seen = {}
    local function add_win(w)
      if w and w.address and not seen[w.address] then
        seen[w.address] = true
        table.insert(order, w)
      end
    end

    -- Index 1: starting window so the first step lands on index 2 (prev_win).
    if active then
      add_win(active)
    end
    if prev_win then
      add_win(prev_win)
    end

    -- Remaining windows in the current workspace in `dir` order.
    if #cur_wins > 0 then
      local start_win_idx = 1
      if anchor then
        for i, w in ipairs(cur_wins) do
          if w.address == anchor.address then
            start_win_idx = i
            break
          end
        end
      end
      for offset = 0, #cur_wins - 1 do
        local i = ((start_win_idx - 1 + offset * dir) % #cur_wins) + 1
        add_win(cur_wins[i])
      end
    end

    -- Remaining workspaces in `dir` order.
    for ws_offset = 1, #workspaces - 1 do
      local ws_i = ((start_ws_idx - 1 + ws_offset * dir) % #workspaces) + 1
      local wins = get_visible_workspace_windows(workspaces[ws_i].id)
      if dir == 1 then
        for i = 1, #wins do
          add_win(wins[i])
        end
      else
        for i = #wins, 1, -1 do
          add_win(wins[i])
        end
      end
    end

    return order
  end

  local function focus_window(target)
    session.expected_addr = target.address
    hl.dispatch(hl.dsp.focus({ window = "address:" .. target.address }))

    local active = hl.get_active_window()
    if not active then
      return
    end

    if keep_fullscreen_on_top and (active.fullscreen or 0) ~= 0 and active.workspace then
      for _, other in ipairs(hl.get_workspace_windows(active.workspace)) do
        if other.address ~= active.address and other.floating and not other.pinned and other.allowed_over_fullscreen then
          hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom", window = other }))
        end
      end
    end

    hl.dispatch(hl.dsp.window.bring_to_top())
  end

  local function cycle(dir)
    if not session.active then
      local active = hl.get_active_window()
      local order = build_order(active, dir)
      if #order == 0 then
        return
      end
      session.active = true
      session.base_dir = dir
      session.order = order
      session.idx = 1
      if release_timer then
        release_timer:set_enabled(true)
      end
    end

    local count = #session.order
    if count == 0 then
      reset_session()
      return
    end

    local delta = (dir == session.base_dir) and 1 or -1
    session.idx = ((session.idx - 1 + delta) % count) + 1

    local target = session.order[session.idx]
    if target then
      focus_window(target)
    end
  end

  o.rebind(next_key, "Focus on next window (MRU + across workspaces)", function()
    cycle(1)
  end)

  o.rebind(prev_key, "Focus on previous window (MRU + across workspaces)", function()
    cycle(-1)
  end)

  hl.on("input.keyboard.key", function()
    if session.active and not is_alt_held() then
      reset_session()
    end
  end)
end

return M
