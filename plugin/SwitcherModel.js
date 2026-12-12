// Pure state parsing, normalization, and layout helpers for Better Alt+Tab.
// Designed to run both inside Quickshell QML and Node.js unit tests.

var MAX_ROWS = 32
var MAX_GROUPS_PER_ROW = 32
var MAX_WINDOWS_PER_GROUP = 64
var MAX_WORKSPACES = 64
var MAX_STRING_LEN = 256

function clampText(value, maxLen) {
  var limit = maxLen || MAX_STRING_LEN
  var str = String(value === undefined || value === null ? "" : value)
  str = str.replace(/[\r\n\t]+/g, " ").replace(/^\s+|\s+$/g, "")
  if (str.length > limit) return str.slice(0, limit - 1) + "\u2026"
  return str
}

function normalizeAddress(addr) {
  var raw = String(addr === undefined || addr === null ? "" : addr).trim().toLowerCase()
  if (raw.indexOf("0x") === 0) raw = raw.slice(2)
  raw = raw.replace(/^0+/, "")
  return raw
}

function isValidHexAddress(addr) {
  var raw = String(addr === undefined || addr === null ? "" : addr).trim()
  return /^(0x)?[0-9a-fA-F]{1,32}$/.test(raw)
}

function toSafeHyprAddress(addr) {
  if (!isValidHexAddress(addr)) return ""
  var raw = String(addr).trim().toLowerCase()
  return raw.indexOf("0x") === 0 ? raw : ("0x" + raw)
}

function normalizeId(rawId) {
  var s = String(rawId === undefined || rawId === null ? "" : rawId).trim()
  if (s.length > 160) s = s.slice(0, 160)
  return s
}

function toInt(value, fallback) {
  var n = Number(value)
  return isFinite(n) ? Math.round(n) : fallback
}

function sanitizeWindow(raw) {
  if (!raw || typeof raw !== "object") return null
  var addr = toSafeHyprAddress(raw.address)
  if (!addr) return null
  return {
    address: addr,
    normAddress: normalizeAddress(addr),
    windowClass: clampText(raw["class"] || raw.windowClass || "", 128),
    initialClass: clampText(raw.initialClass || raw.initial_class || "", 128),
    title: clampText(raw.title || "", 200),
    workspaceId: toInt(raw.workspaceId, 0),
    width: Math.max(0, toInt(raw.width, 0)),
    height: Math.max(0, toInt(raw.height, 0)),
    isOrigin: raw.isOrigin === true,
    isSelected: raw.isSelected === true,
    minimized: raw.minimized === true,
    fullscreen: raw.fullscreen === true,
    floating: raw.floating === true
  }
}

function sanitizeGroup(raw) {
  if (!raw || typeof raw !== "object") return null
  var wsId = toInt(raw.workspaceId, 0)
  var rawWins = Array.isArray(raw.windows) ? raw.windows : []
  var wins = []
  var cap = Math.min(rawWins.length, MAX_WINDOWS_PER_GROUP)
  for (var i = 0; i < cap; i++) {
    var w = sanitizeWindow(rawWins[i])
    if (w) wins.push(w)
  }
  return {
    workspaceId: wsId,
    workspaceName: clampText(raw.workspaceName || String(wsId), 32),
    isCurrent: raw.isCurrent === true,
    isSelected: raw.isSelected === true,
    isEmpty: raw.isEmpty === true || wins.length === 0,
    windows: wins
  }
}

function parseStatePayload(rawText) {
  if (typeof rawText !== "string" || rawText.trim() === "") return null
  var parsed
  try {
    parsed = JSON.parse(rawText)
  } catch (e) {
    return null
  }
  if (!parsed || typeof parsed !== "object") return null

  var rows = []
  var rawRows = Array.isArray(parsed.rows) ? parsed.rows : []
  var rowCap = Math.min(rawRows.length, MAX_ROWS)
  for (var r = 0; r < rowCap; r++) {
    var rawRow = rawRows[r]
    var rawGroups = rawRow && Array.isArray(rawRow.groups) ? rawRow.groups : []
    var groups = []
    var groupCap = Math.min(rawGroups.length, MAX_GROUPS_PER_ROW)
    for (var g = 0; g < groupCap; g++) {
      var group = sanitizeGroup(rawGroups[g])
      if (group) groups.push(group)
    }
    if (groups.length > 0) rows.push({ groups: groups })
  }

  var workspaces = []
  var rawWs = Array.isArray(parsed.workspaces) ? parsed.workspaces : []
  var wsCap = Math.min(rawWs.length, MAX_WORKSPACES)
  for (var i = 0; i < wsCap; i++) {
    var ws = rawWs[i]
    if (!ws || typeof ws !== "object") continue
    var wsId = toInt(ws.id, 0)
    workspaces.push({
      id: wsId,
      name: clampText(ws.name || String(wsId), 32),
      count: Math.max(0, toInt(ws.count, 0)),
      isCurrent: ws.isCurrent === true,
      isSelected: ws.isSelected === true
    })
  }

  var selectedAddr = toSafeHyprAddress(parsed.selectedAddress)
  var originAddr = toSafeHyprAddress(parsed.originAddress)

  var keyParts = []
  for (var kr = 0; kr < rows.length; kr++) {
    var rowParts = []
    var rGroups = rows[kr].groups
    for (var kg = 0; kg < rGroups.length; kg++) {
      var grp = rGroups[kg]
      var winAddrs = []
      for (var kw = 0; kw < grp.windows.length; kw++) {
        winAddrs.push(grp.windows[kw].normAddress + (grp.windows[kw].minimized ? "m" : ""))
      }
      rowParts.push(grp.workspaceId + ":" + (grp.isCurrent ? "c" : "") + (grp.isEmpty ? "e" : winAddrs.join(",")))
    }
    keyParts.push(rowParts.join("|"))
  }

  return {
    instanceId: clampText(parsed.instanceId || "", 64),
    seq: Math.max(0, toInt(parsed.seq, 0)),
    visible: parsed.visible === true,
    layoutKey: keyParts.join(";"),
    monitorName: clampText(parsed.monitorName || "", 64),
    originWorkspaceId: toInt(parsed.originWorkspaceId, 0),
    originAddress: originAddr,
    originNormAddress: normalizeAddress(originAddr),
    selectedWorkspaceId: toInt(parsed.selectedWorkspaceId, 0),
    selectedAddress: selectedAddr,
    selectedNormAddress: normalizeAddress(selectedAddr),
    selectedTitle: clampText(parsed.selectedTitle || "", 200),
    selectedClass: clampText(parsed.selectedClass || "", 128),
    cardWidth: Math.max(110, Math.min(360, toInt(parsed.cardWidth, 232))),
    cardHeight: Math.max(80, Math.min(260, toInt(parsed.cardHeight, 156))),
    rows: rows,
    workspaces: workspaces
  }
}

function findSelectedWindow(state) {
  if (!state || !Array.isArray(state.rows)) return null
  var targetNorm = state.selectedNormAddress || normalizeAddress(state.selectedAddress)
  if (!targetNorm) return null
  for (var r = 0; r < state.rows.length; r++) {
    var groups = state.rows[r].groups || []
    for (var g = 0; g < groups.length; g++) {
      var wins = groups[g].windows || []
      for (var w = 0; w < wins.length; w++) {
        if (wins[w].normAddress === targetNorm) return wins[w]
      }
    }
  }
  return null
}

function findSelectedRowIndex(rows, selectedNormAddress, selectedWorkspaceId) {
  if (!Array.isArray(rows)) return -1
  var fallbackWsRow = -1
  for (var r = 0; r < rows.length; r++) {
    var groups = rows[r].groups || []
    for (var g = 0; g < groups.length; g++) {
      var group = groups[g]
      if (selectedWorkspaceId && group.workspaceId === selectedWorkspaceId && fallbackWsRow === -1) {
        fallbackWsRow = r
      }
      var wins = group.windows || []
      for (var w = 0; w < wins.length; w++) {
        if (selectedNormAddress && wins[w].normAddress === selectedNormAddress) {
          return r
        }
      }
    }
  }
  return fallbackWsRow
}

function computePreviewSize(winWidth, winHeight, maxW, maxH) {
  var safeMaxW = Math.max(40, Number(maxW) || 200)
  var safeMaxH = Math.max(30, Number(maxH) || 120)
  var w = Number(winWidth) || 0
  var h = Number(winHeight) || 0
  var ratio = (w > 0 && h > 0) ? (w / h) : (16 / 10)
  if (ratio < 0.55) ratio = 0.55
  if (ratio > 2.4) ratio = 2.4

  var boxRatio = safeMaxW / safeMaxH
  var outW, outH
  if (ratio >= boxRatio) {
    outW = safeMaxW
    outH = Math.round(safeMaxW / ratio)
  } else {
    outH = safeMaxH
    outW = Math.round(safeMaxH * ratio)
  }
  return {
    width: Math.max(24, Math.min(safeMaxW, outW)),
    height: Math.max(24, Math.min(safeMaxH, outH))
  }
}

function appDisplayName(winClass, fallbackTitle) {
  var c = clampText(winClass || "", 80)
  if (!c) return clampText(fallbackTitle || "", 80)
  // Strip chrome webapp prefix for cleaner display if needed.
  if (c.indexOf("chrome-") === 0) {
    var stripped = c.slice(7).split("__")[0].replace(/-Default$/i, "")
    if (stripped.length > 0) return stripped
  }
  var parts = c.split(".")
  var tail = parts[parts.length - 1]
  return tail || c
}
