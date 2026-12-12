import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "SwitcherModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  property bool opened: false
  property string lastInstanceId: ""
  property int lastSeq: -1
  property string lastLayoutKey: ""
  property var switcherState: null
  property var layoutRows: []
  property var layoutWorkspaces: []
  property string monitorName: ""
  property int originWorkspaceId: 0
  property string originNormAddress: ""
  property int selectedWorkspaceId: 0
  property string selectedAddress: ""
  property string selectedNormAddress: ""
  property string selectedTitle: ""
  property string selectedClass: ""
  property int cardWidth: 232
  property int cardHeight: 156
  property int toplevelRevision: 0

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
  readonly property string stateFilePath: runtimeDir + "/better_alt_tab_state.json"

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: stateFile
    property bool failed: false
    path: root.stateFilePath
    blockLoading: true
    watchChanges: false
    printErrors: false
    onLoadFailed: failed = true
  }

  // Keep Hyprland toplevel list fresh while switcher is open so ScreencopyView
  // always finds the right Wayland toplevel for every window address.
  Connections {
    target: Hyprland.toplevels
    function onValuesChanged() {
      root.toplevelRevision++
    }
  }

  readonly property var toplevelByNormAddr: {
    var _rev = root.toplevelRevision
    var map = ({})
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var hlTop = list[i]
      if (!hlTop) continue
      var norm = Model.normalizeAddress(hlTop.address)
      if (!norm && hlTop.lastIpcObject && hlTop.lastIpcObject.address) {
        norm = Model.normalizeAddress(hlTop.lastIpcObject.address)
      }
      if (norm && hlTop.wayland) {
        map[norm] = hlTop.wayland
      }
    }
    return map
  }

  function toplevelForAddress(addr) {
    var norm = Model.normalizeAddress(addr)
    return norm ? (root.toplevelByNormAddr[norm] || null) : null
  }

  function resolveIconForWindow(winClass, initialClass) {
    var candidates = [winClass, initialClass]
    for (var c = 0; c < candidates.length; c++) {
      var raw = Model.normalizeId(candidates[c])
      if (!raw) continue
      var entry = DesktopEntries.byId(raw) || DesktopEntries.heuristicLookup(raw)
      if (entry && entry.icon) {
        var p = Quickshell.iconPath(entry.icon, true)
        if (p) return p
      }
      // Reverse-DNS tail fallback (e.g. com.anthropic.Claude -> Claude / claude)
      var parts = raw.split(".")
      for (var i = parts.length - 1; i >= 0; i--) {
        var seg = parts[i]
        if (!seg || seg.length <= 1) continue
        var sub = DesktopEntries.byId(seg) || DesktopEntries.byId(seg.toLowerCase()) || DesktopEntries.heuristicLookup(seg.toLowerCase())
        if (sub && sub.icon) {
          var sp = Quickshell.iconPath(sub.icon, true)
          if (sp) return sp
        }
      }
      var direct = Quickshell.iconPath(raw.toLowerCase(), true)
      if (direct) return direct
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function applyStateText(rawText) {
    var parsed = Model.parseStatePayload(rawText)
    if (!parsed) return
    if (parsed.instanceId && parsed.instanceId !== root.lastInstanceId) {
      root.lastInstanceId = parsed.instanceId
      root.lastSeq = -1
    }
    if (parsed.seq > 0 && parsed.seq < root.lastSeq) return
    root.lastSeq = parsed.seq
    if (!parsed.visible) {
      root.opened = false
      root.lastLayoutKey = ""
      root.switcherState = parsed
      return
    }
    var wasOpen = root.opened
    if (!wasOpen) {
      Hyprland.refreshToplevels()
      root.toplevelRevision++
    }
    root.monitorName = parsed.monitorName
    root.originWorkspaceId = parsed.originWorkspaceId
    root.originNormAddress = parsed.originNormAddress
    root.selectedWorkspaceId = parsed.selectedWorkspaceId
    root.selectedAddress = parsed.selectedAddress
    root.selectedNormAddress = parsed.selectedNormAddress
    root.selectedTitle = parsed.selectedTitle
    root.selectedClass = parsed.selectedClass
    root.cardWidth = parsed.cardWidth
    root.cardHeight = parsed.cardHeight
    root.switcherState = parsed

    // Only rebuild Repeater models when the workspace/window layout actually
    // changed, so Tab/Arrow/Number navigation updates selection at full frame
    // rate without recreating ScreencopyView delegates.
    if (!wasOpen || parsed.layoutKey !== root.lastLayoutKey) {
      root.lastLayoutKey = parsed.layoutKey
      root.layoutRows = parsed.rows
      root.layoutWorkspaces = parsed.workspaces
    }
    root.opened = true
  }

  function syncFromFile() {
    stateFile.failed = false
    stateFile.reload()
    stateFile.waitForJob()
    if (stateFile.failed) return
    var raw = String(stateFile.text() || "")
    if (raw.length > 0) applyStateText(raw)
  }

  // Called by `omarchy-shell shell summon dungeonkim.better-alt-tab [payload]`
  function open(payloadJson) {
    var trimmed = String(payloadJson || "").trim()
    if (trimmed.length > 2 && trimmed !== "{}") {
      applyStateText(trimmed)
    } else {
      syncFromFile()
    }
  }

  function close() {
    root.opened = false
  }

  function commitClickAddress(addr) {
    var safe = Model.toSafeHyprAddress(addr)
    if (!safe) return
    root.opened = false
    Quickshell.execDetached([
      "hyprctl", "eval",
      "if _better_alt_tab_commit_click then _better_alt_tab_commit_click('" + safe + "') end"
    ])
  }

  function commitClickWorkspace(wsId) {
    var id = parseInt(wsId, 10)
    if (!isFinite(id) || id <= 0) return
    root.opened = false
    Quickshell.execDetached([
      "hyprctl", "eval",
      "if _better_alt_tab_commit_workspace then _better_alt_tab_commit_workspace(" + id + ") end"
    ])
  }

  function hoverSelectAddress(addr) {
    var safe = Model.toSafeHyprAddress(addr)
    if (!safe) return
    Quickshell.execDetached([
      "hyprctl", "eval",
      "if _better_alt_tab_hover_select then _better_alt_tab_hover_select('" + safe + "') end"
    ])
  }

  function closeWindowAddress(addr) {
    var safe = Model.toSafeHyprAddress(addr)
    if (!safe) return
    Quickshell.execDetached([
      "hyprctl", "eval",
      "if _better_alt_tab_close_window then _better_alt_tab_close_window('" + safe + "') end"
    ])
  }

  function cancelSession() {
    root.opened = false
    Quickshell.execDetached([
      "hyprctl", "eval",
      "if _better_alt_tab_cancel then _better_alt_tab_cancel() end"
    ])
  }

  // Fast IPC endpoint called by better_alt_tab.lua via `omarchy-shell -q dungeonkim.better-alt-tab sync`.
  ShellIpc {
    target: "dungeonkim.better-alt-tab"

    function sync() {
      root.syncFromFile()
      return "ok"
    }

    function hide() {
      root.opened = false
      return "ok"
    }

    function status() {
      return root.opened ? "open" : "closed"
    }
  }

  readonly property var activeScreen: {
    var screens = Quickshell.screens
    if (!screens || screens.length === 0) return null
    var wantedName = root.monitorName
      ? root.monitorName
      : (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
    if (wantedName) {
      for (var i = 0; i < screens.length; i++) {
        if (screens[i] && screens[i].name === wantedName) return screens[i]
      }
    }
    return screens[0]
  }

  // Keep the overlay window unloaded when closed so zero ScreencopyView
  // sessions run while idle.
  Loader {
    id: windowLoader
    active: root.opened
    sourceComponent: overlayComponent
  }

  Component {
    id: overlayComponent

    PanelWindow {
      id: overlayWin

      screen: root.activeScreen
      color: "transparent"
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      // Hyprland Lua submap owns keyboard handling so Alt+Tab / Arrows / 1-0
      // stay 100% synchronous with zero release races, while pointer clicks
      // still land directly on this overlay.
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "better-alt-tab"

      readonly property var selectedWin: Model.findSelectedWindow({
        rows: root.layoutRows,
        selectedNormAddress: root.selectedNormAddress,
        selectedAddress: root.selectedAddress
      })
      readonly property int cardWidth: root.cardWidth
      readonly property int cardHeight: root.cardHeight
      readonly property int outerRadius: Math.max(10, Math.min(18, Style.cornerRadius > 0 ? Style.cornerRadius + 4 : 12))
      readonly property int groupRadius: Math.max(8, Math.min(14, Style.cornerRadius > 0 ? Style.cornerRadius + 1 : 9))
      readonly property int maxPanelWidth: Math.max(420, Math.floor(overlayWin.width * 0.92))
      readonly property int maxRowsHeight: Math.max(220, Math.floor(overlayWin.height * 0.74))
      readonly property int selectedRowIdx: Model.findSelectedRowIndex(root.layoutRows, root.selectedNormAddress, root.selectedWorkspaceId)

      function ensureSelectedRowVisible() {
        var maxScroll = Math.max(0, rowsColumn.implicitHeight - rowsFlick.height)
        if (rowsFlick.height <= 0 || maxScroll <= 0) {
          rowsFlick.contentY = 0
          return
        }
        if (selectedRowIdx < 0 || selectedRowIdx >= rowRepeater.count) {
          if (rowsFlick.contentY > maxScroll) rowsFlick.contentY = maxScroll
          return
        }
        var rowItem = rowRepeater.itemAt(selectedRowIdx)
        if (!rowItem || rowItem.height <= 0) return
        var topY = rowItem.y
        var bottomY = rowItem.y + rowItem.height
        if (topY < rowsFlick.contentY) {
          rowsFlick.contentY = Math.max(0, topY - Style.space(6))
        } else if (bottomY > rowsFlick.contentY + rowsFlick.height) {
          rowsFlick.contentY = Math.min(maxScroll, bottomY - rowsFlick.height + Style.space(6))
        }
      }

      onSelectedRowIdxChanged: Qt.callLater(ensureSelectedRowVisible)
      Component.onCompleted: {
        enterAnim.start()
        Qt.callLater(ensureSelectedRowVisible)
      }

      ParallelAnimation {
        id: enterAnim
        NumberAnimation {
          target: panelCard
          property: "opacity"
          from: 0
          to: 1
          duration: Style.duration(140)
          easing.type: Easing.OutCubic
        }
        NumberAnimation {
          target: panelCard
          property: "scale"
          from: 0.96
          to: 1.0
          duration: Style.duration(150)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
        NumberAnimation {
          target: scrim
          property: "opacity"
          from: 0
          to: 1
          duration: Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }

      // Dimmed backdrop; clicking outside the switcher cancels cleanly.
      Rectangle {
        id: scrim
        anchors.fill: parent
        color: Util.alpha(Commons.Color.background, 0.36)

        MouseArea {
          anchors.fill: parent
          onClicked: root.cancelSession()
        }
      }

      // Centered Windows-style Alt+Tab switcher container.
      Rectangle {
        id: panelCard
        anchors.centerIn: parent
        width: Math.min(overlayWin.maxPanelWidth, Math.max(Style.space(360), contentCol.implicitWidth + Style.space(36)))
        height: Math.min(Math.floor(overlayWin.height * 0.88), contentCol.implicitHeight + Style.space(32))
        radius: overlayWin.outerRadius
        color: Util.alpha(Commons.Color.background, 0.95)
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.border, 0.45)

        // Swallow clicks inside the panel so they don't hit the cancel scrim.
        MouseArea {
          anchors.fill: parent
        }

        Column {
          id: contentCol
          anchors.centerIn: parent
          width: Math.min(overlayWin.maxPanelWidth - Style.space(36), Math.max(headerRow.implicitWidth, rowsColumn.implicitWidth, footerBar.implicitWidth))
          spacing: Style.space(14)

          // ── Top-center selected app title (Requirement 4) ──────────────────
          Item {
            width: parent.width
            height: headerRow.implicitHeight

            Row {
              id: headerRow
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(8)

              Image {
                visible: !!overlayWin.selectedWin
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(20)
                height: Style.space(20)
                source: overlayWin.selectedWin
                  ? root.resolveIconForWindow(overlayWin.selectedWin.windowClass, overlayWin.selectedWin.initialClass)
                  : ""
                smooth: true
                mipmap: true
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(40, 40)
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(Style.space(180), overlayWin.maxPanelWidth - Style.space(210)))
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: {
                  if (overlayWin.selectedWin) {
                    return overlayWin.selectedWin.title || Model.appDisplayName(overlayWin.selectedWin.windowClass, strings.t("untitledWindow"))
                  }
                  if (root.selectedTitle) {
                    return root.selectedTitle
                  }
                  if (root.selectedWorkspaceId > 0) {
                    return strings.t("emptyWorkspace").arg(Commons.I18n.formatNumber(root.selectedWorkspaceId))
                  }
                  return strings.t("untitledWindow")
                }
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.title
                font.bold: true
              }

              // Workspace indicator pill next to the title.
              Rectangle {
                visible: root.selectedWorkspaceId > 0
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(20)
                width: titleWsText.implicitWidth + Style.space(12)
                radius: height / 2
                color: (root.selectedWorkspaceId === root.originWorkspaceId)
                  ? Util.alpha(Commons.Color.accent, 0.24)
                  : Util.alpha(Commons.Color.foreground, 0.10)
                border.width: 1
                border.color: (root.selectedWorkspaceId === root.originWorkspaceId)
                  ? Util.alpha(Commons.Color.accent, 0.70)
                  : Util.alpha(Commons.Color.foreground, 0.18)

                Text {
                  id: titleWsText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: {
                    if (root.selectedWorkspaceId <= 0) return ""
                    var base = strings.t("workspacePrefix").arg(Commons.I18n.formatNumber(root.selectedWorkspaceId))
                    if (overlayWin.selectedWin && overlayWin.selectedWin.minimized) {
                      return base + " · " + strings.t("hiddenBadge")
                    }
                    if (root.selectedWorkspaceId === root.originWorkspaceId) {
                      return base + " · " + strings.t("currentBadge")
                    }
                    return base
                  }
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          // ── Workspace-grouped horizontal preview rows (Requirements 2, 3, 5) ─
          Flickable {
            id: rowsFlick
            width: parent.width
            height: Math.min(overlayWin.maxRowsHeight, rowsColumn.implicitHeight)
            contentWidth: width
            contentHeight: rowsColumn.implicitHeight
            clip: true
            interactive: rowsColumn.implicitHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds

            onHeightChanged: Qt.callLater(overlayWin.ensureSelectedRowVisible)
            onContentHeightChanged: Qt.callLater(overlayWin.ensureSelectedRowVisible)

            Behavior on contentY {
              NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
            }

            Column {
              id: rowsColumn
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(12)

              Repeater {
                id: rowRepeater
                model: root.layoutRows

                delegate: Row {
                  id: groupRow
                  required property var modelData
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: Style.space(12)

                  Repeater {
                    model: groupRow.modelData ? groupRow.modelData.groups : []

                    delegate: Rectangle {
                      id: wsGroup
                      required property var modelData
                      readonly property bool isCurrentWs: modelData.workspaceId === root.originWorkspaceId
                      readonly property bool isSelectedWs: modelData.workspaceId === root.selectedWorkspaceId
                      readonly property bool isEmptyWs: modelData.isEmpty === true || !modelData.windows || modelData.windows.length === 0

                      width: wsGroupInner.implicitWidth + Style.space(18)
                      height: wsGroupInner.implicitHeight + Style.space(32)
                      radius: overlayWin.groupRadius
                      color: wsGroup.isCurrentWs
                        ? Util.alpha(Commons.Color.accent, 0.08)
                        : Util.alpha(Commons.Color.foreground, 0.03)
                      border.width: wsGroup.isSelectedWs ? 1.5 : 1
                      border.color: wsGroup.isSelectedWs
                        ? Util.alpha(Commons.Color.accent, 0.72)
                        : (wsGroup.isCurrentWs
                          ? Util.alpha(Commons.Color.accent, 0.36)
                          : Util.alpha(Commons.Color.foreground, 0.14))

                      // Small workspace number badge in top-left corner (Requirement 2).
                      Rectangle {
                        id: wsCornerBadge
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.topMargin: Style.space(5)
                        anchors.leftMargin: Style.space(9)
                        z: 2
                        height: Style.space(16)
                        width: Math.max(Style.space(18), wsNumRow.implicitWidth + Style.space(8))
                        radius: Style.space(4)
                        color: wsGroup.isCurrentWs
                          ? Commons.Color.accent
                          : (wsGroup.isSelectedWs
                            ? Util.alpha(Commons.Color.accent, 0.28)
                            : Util.alpha(Commons.Color.foreground, 0.12))

                        Row {
                          id: wsNumRow
                          anchors.centerIn: parent
                          spacing: Style.space(3)

                          Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: String(wsGroup.modelData.workspaceName || wsGroup.modelData.workspaceId)
                            color: wsGroup.isCurrentWs ? Commons.Color.background : Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.caption
                            font.bold: true
                          }
                        }
                      }

                      // Horizontal row of live window preview cards inside this workspace group (Requirement 3).
                      Row {
                        id: wsGroupInner
                        anchors.top: parent.top
                        anchors.topMargin: Style.space(24)
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Style.space(8)

                        Repeater {
                          model: wsGroup.isEmptyWs ? [] : wsGroup.modelData.windows

                          delegate: WindowPreviewCard {
                            required property var modelData
                            windowData: modelData
                            toplevel: root.toplevelForAddress(modelData.address)
                            appIconSource: root.resolveIconForWindow(modelData.windowClass, modelData.initialClass)
                            currentBadgeText: strings.t("currentBadge")
                            hiddenBadgeText: strings.t("hiddenBadge")
                            untitledText: strings.t("untitledWindow")
                            cardWidth: overlayWin.cardWidth
                            cardHeight: overlayWin.cardHeight
                            isSelected: root.selectedNormAddress === modelData.normAddress
                            isOrigin: root.originNormAddress === modelData.normAddress
                            liveCapture: root.opened
                            onClicked: function(addr) { root.commitClickAddress(addr) }
                            onHovered: function(addr) { root.hoverSelectAddress(addr) }
                            onCloseRequested: function(addr) { root.closeWindowAddress(addr) }
                          }
                        }

                        // Empty workspace card (shown when current WS is empty or user jumps to an empty WS via 1-0).
                        Rectangle {
                          visible: wsGroup.isEmptyWs
                          width: overlayWin.cardWidth
                          height: overlayWin.cardHeight
                          radius: Math.max(6, overlayWin.groupRadius - 2)
                          color: (root.selectedAddress === "" && root.selectedWorkspaceId === wsGroup.modelData.workspaceId)
                            ? Util.alpha(Commons.Color.accent, 0.16)
                            : Util.alpha(Commons.Color.foreground, 0.03)
                          border.width: (root.selectedAddress === "" && root.selectedWorkspaceId === wsGroup.modelData.workspaceId) ? 2 : 1
                          border.color: (root.selectedAddress === "" && root.selectedWorkspaceId === wsGroup.modelData.workspaceId)
                            ? Commons.Color.accent
                            : Util.alpha(Commons.Color.foreground, 0.12)

                          Text {
                            anchors.centerIn: parent
                            width: parent.width - Style.space(16)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            text: strings.t("emptyWorkspace").arg(Commons.I18n.formatNumber(wsGroup.modelData.workspaceId))
                            color: Util.alpha(Commons.Color.popups.text, 0.65)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.bodySmall
                          }

                          MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.commitClickWorkspace(wsGroup.modelData.workspaceId)
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // ── Compact footer: workspace indicator pills + subtle key hints ────
          Item {
            id: footerBar
            width: parent.width
            height: Math.max(wsStrip.implicitHeight, keyHints.implicitHeight)
            implicitWidth: wsStrip.implicitWidth + keyHints.implicitWidth + Style.space(24)

            Row {
              id: wsStrip
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(5)

              Repeater {
                model: root.layoutWorkspaces

                delegate: Rectangle {
                  required property var modelData
                  readonly property bool isCur: modelData.id === root.originWorkspaceId
                  readonly property bool isSel: modelData.id === root.selectedWorkspaceId
                  height: Style.space(20)
                  width: Math.max(Style.space(22), pillText.implicitWidth + Style.space(10))
                  radius: Style.space(5)
                  color: isSel
                    ? Commons.Color.accent
                    : (isCur ? Util.alpha(Commons.Color.accent, 0.22) : Util.alpha(Commons.Color.foreground, 0.08))
                  border.width: isCur && !isSel ? 1 : 0
                  border.color: Util.alpha(Commons.Color.accent, 0.65)

                  Text {
                    id: pillText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(modelData.name || modelData.id)
                    color: isSel ? Commons.Color.background : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: isSel || isCur
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.commitClickWorkspace(modelData.id)
                  }
                }
              }
            }

            Row {
              id: keyHints
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)

              Text {
                textFormat: Text.PlainText
                text: strings.t("hintTab") + "  ·  " + strings.t("hintArrows") + "  ·  " + strings.t("hintNumbers") + "  ·  " + strings.t("hintClose") + "  ·  " + strings.t("hintCancel")
                color: Util.alpha(Commons.Color.popups.text, 0.52)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }
    }
  }
}
