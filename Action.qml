import QtQuick
import qs.Commons
import qs.Commons as Commons

Rectangle {
  id: action
  required property string label
  property string glyph: ""
  property bool filled: false
  property bool selected: false
  readonly property var ink: Commons.Color.menu
  signal triggered()
  opacity: enabled ? 1 : 0.45
  implicitWidth: caption.implicitWidth + Style.space(glyph ? 50 : 24)
  implicitHeight: Style.space(36)
  radius: Style.cornerRadius
  activeFocusOnTab: true
  Accessible.role: Accessible.Button
  Accessible.name: label
  Accessible.onPressAction: triggered()
  color: activeFocus || hit.containsMouse || selected ? ink.selectedBackground
    : filled ? Util.alpha(ink.text, 0.055) : "transparent"
  border.width: activeFocus || selected ? 1 : 0
  border.color: ink.border
  Keys.onReturnPressed: event => { if (!event.isAutoRepeat) triggered() }
  Keys.onEnterPressed: event => { if (!event.isAutoRepeat) triggered() }
  Keys.onSpacePressed: event => { if (!event.isAutoRepeat) triggered() }
  Row {
    anchors.centerIn: parent
    spacing: Style.space(8)
    Label {
      visible: !!action.glyph
      text: action.glyph
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      color: action.ink.selectedText
      anchors.verticalCenter: parent.verticalCenter
    }
    Label {
      id: caption
      text: action.label
      width: Math.min(implicitWidth, Math.max(0, action.width - Style.space(action.glyph ? 34 : 12)))
      anchors.verticalCenter: parent.verticalCenter
    }
  }
  MouseArea {
    id: hit
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: action.triggered()
  }
}
