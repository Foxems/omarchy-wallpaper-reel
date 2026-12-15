import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

Controls.TextField {
  Layout.fillWidth: true
  Accessible.name: placeholderText
  maximumLength: 128
  color: Commons.Color.menu.text
  placeholderTextColor: Util.alpha(color,0.7)
  font.family: Style.font.menuFamily
  font.pixelSize: Style.font.subtitle
  background: Rectangle {
    color: Util.alpha(Commons.Color.menu.text,0.06)
    border.color: parent.activeFocus ? Commons.Color.accent : Commons.Color.menu.border
    radius: Style.cornerRadius
  }
}
