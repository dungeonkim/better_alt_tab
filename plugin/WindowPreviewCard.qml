import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "SwitcherModel.js" as Model

Item {
  id: card

  required property var windowData
  required property var toplevel
  required property string appIconSource
  required property string currentBadgeText
  required property string hiddenBadgeText
  required property string untitledText
  required property int cardWidth
  required property int cardHeight
  required property bool isSelected
  required property bool isOrigin
  required property bool liveCapture

  readonly property bool isMinimized: !!(windowData && windowData.minimized === true)

  signal clicked(string address)
  signal hovered(string address)
  signal closeRequested(string address)

  readonly property bool compactCard: cardWidth < 170
  readonly property int pad: Style.space(compactCard ? 6 : 8)
  readonly property int captionHeight: Style.space(compactCard ? 18 : 22)
  readonly property int previewAreaWidth: Math.max(40, cardWidth - pad * 2)
  readonly property int previewAreaHeight: Math.max(40, cardHeight - pad * 2 - captionHeight - Style.space(compactCard ? 4 : 6))
  readonly property var previewDim: Model.computePreviewSize(
    windowData ? windowData.width : 0,
    windowData ? windowData.height : 0,
    previewAreaWidth,
    previewAreaHeight
  )
  readonly property int cardRadius: Math.max(6, Math.min(12, Style.cornerRadius > 0 ? Style.cornerRadius : 8))
  readonly property int previewRadius: Math.max(4, cardRadius - 2)
  readonly property bool hasLivePreview: !!toplevel && screencopy.hasContent
  readonly property string displayTitle: (windowData && windowData.title)
    ? windowData.title
    : (windowData && windowData.windowClass ? Model.appDisplayName(windowData.windowClass, untitledText) : untitledText)

  implicitWidth: cardWidth
  implicitHeight: cardHeight
  width: cardWidth
  height: cardHeight

  // Card plate with crisp selection border and subtle hover feedback.
  Rectangle {
    id: plate
    anchors.fill: parent
    radius: card.cardRadius
    color: card.isSelected
      ? Util.alpha(Commons.Color.accent, 0.18)
      : (mouseArea.containsMouse
        ? Util.alpha(Commons.Color.foreground, 0.09)
        : Util.alpha(Commons.Color.foreground, 0.04))
    border.width: card.isSelected ? 2 : 1
    border.color: card.isSelected
      ? Commons.Color.accent
      : (card.isOrigin
        ? Util.alpha(Commons.Color.accent, 0.45)
        : (mouseArea.containsMouse
          ? Util.alpha(Commons.Color.foreground, 0.28)
          : Util.alpha(Commons.Color.foreground, 0.10)))

    Behavior on color {
      ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
    Behavior on border.color {
      ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
  }

  // Preview stage (actual live window contents via ScreencopyView, with icon fallback).
  Item {
    id: previewStage
    anchors.top: parent.top
    anchors.topMargin: card.pad
    anchors.horizontalCenter: parent.horizontalCenter
    width: card.previewAreaWidth
    height: card.previewAreaHeight

    // Subtle dark backdrop behind the aspect-fitted live preview.
    Rectangle {
      anchors.fill: parent
      radius: card.previewRadius
      color: Util.alpha(Commons.Color.background, 0.55)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.08)
    }

    // Aspect-fitted clipped container for ScreencopyView.
    Item {
      id: previewBox
      anchors.centerIn: parent
      width: card.previewDim.width
      height: card.previewDim.height
      opacity: card.isMinimized ? (card.isSelected ? 0.92 : 0.56) : 1.0
      layer.enabled: card.hasLivePreview
      layer.smooth: true
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: previewMask
      }

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
      }

      ScreencopyView {
        id: screencopy
        anchors.fill: parent
        captureSource: card.liveCapture ? card.toplevel : null
        live: card.liveCapture
        paintCursor: false
      }
    }

    Rectangle {
      id: previewMask
      width: previewBox.width
      height: previewBox.height
      radius: Math.max(3, card.previewRadius - 1)
      visible: false
      layer.enabled: true
    }

    // Fallback when a window preview frame isn't available yet.
    Column {
      anchors.centerIn: parent
      spacing: Style.space(6)
      visible: !card.hasLivePreview

      Image {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Style.space(36)
        height: Style.space(36)
        source: card.appIconSource
        smooth: true
        mipmap: true
        asynchronous: true
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(72, 72)
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: card.previewAreaWidth - Style.space(12)
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: Model.appDisplayName(card.windowData ? card.windowData.windowClass : "", card.untitledText)
        color: Util.alpha(Commons.Color.popups.text, 0.65)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    // Current-app badge in top-left corner of the preview when this is the origin active window.
    Rectangle {
      visible: card.isOrigin
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.margins: Style.space(4)
      height: Style.space(16)
      width: originBadgeRow.implicitWidth + Style.space(8)
      radius: height / 2
      color: Util.alpha(Commons.Color.background, 0.86)
      border.width: 1
      border.color: Util.alpha(Commons.Color.accent, 0.75)

      Row {
        id: originBadgeRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(5)
          height: Style.space(5)
          radius: width / 2
          color: Commons.Color.accent
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: card.currentBadgeText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }
    // Hidden-app badge in top-left corner when the window is minimized.
    Rectangle {
      visible: !card.isOrigin && card.isMinimized
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.margins: Style.space(4)
      height: Style.space(16)
      width: hiddenBadgeRow.implicitWidth + Style.space(8)
      radius: height / 2
      color: Util.alpha(Commons.Color.background, 0.86)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.32)

      Row {
        id: hiddenBadgeRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u2212"
          color: Util.alpha(Commons.Color.popups.text, 0.80)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: card.hiddenBadgeText
          color: Util.alpha(Commons.Color.popups.text, 0.85)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }
  }

  // Bottom app icon + window title caption.
  Row {
    id: captionRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: card.pad
    anchors.rightMargin: card.pad
    anchors.bottomMargin: Style.space(6)
    height: card.captionHeight
    spacing: Style.space(6)

    Image {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(15)
      height: Style.space(15)
      source: card.appIconSource
      smooth: true
      mipmap: true
      asynchronous: true
      fillMode: Image.PreserveAspectFit
      sourceSize: Qt.size(32, 32)
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(20, captionRow.width - Style.space(21))
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: card.displayTitle
      color: card.isSelected
        ? Commons.Color.popups.text
        : Util.alpha(Commons.Color.popups.text, card.isMinimized ? 0.58 : 0.82)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: card.isSelected
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: {
      if (card.windowData && card.windowData.address) {
        card.hovered(card.windowData.address)
      }
    }
    onClicked: {
      if (card.windowData && card.windowData.address) {
        card.clicked(card.windowData.address)
      }
    }
  }

  // Top-right close (×) button above card MouseArea so clicking closes the window without focusing it.
  Rectangle {
    id: closeButton
    z: 5
    anchors.top: previewStage.top
    anchors.right: previewStage.right
    anchors.margins: Style.space(4)
    width: Style.space(card.compactCard ? 18 : 20)
    height: width
    radius: Style.space(5)
    opacity: closeMouse.containsMouse
      ? 1.0
      : ((card.isSelected || mouseArea.containsMouse) ? 0.90 : 0.48)
    color: closeMouse.pressed
      ? Commons.Color.urgent
      : (closeMouse.containsMouse
        ? Util.alpha(Commons.Color.urgent, 0.92)
        : Util.alpha(Commons.Color.background, 0.84))
    border.width: 1
    border.color: closeMouse.containsMouse
      ? Commons.Color.urgent
      : Util.alpha(Commons.Color.foreground, 0.28)

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic }
    }
    Behavior on color {
      ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\u2715"
      color: closeMouse.containsMouse ? Commons.Color.background : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    MouseArea {
      id: closeMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        mouse.accepted = true
        if (card.windowData && card.windowData.address) {
          card.closeRequested(card.windowData.address)
        }
      }
    }
  }
}
