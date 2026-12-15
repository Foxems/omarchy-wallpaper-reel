pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons

ColumnLayout {
  id: panel
  required property var manager
  readonly property var tr: manager.strings
  readonly property var conditions: manager.conditions
  spacing: Style.space(10)
  Label { text: panel.tr.t("now").arg(panel.tr.t(panel.conditions.period)).arg(panel.tr.t(panel.conditions.theme)); font.bold: true; Layout.fillWidth: true }
  Label { text: panel.tr.t("clockHelp"); Layout.fillWidth: true; wrapMode: Text.Wrap }
  Label { text: panel.tr.t("location"); font.bold: true }
  Label { text: panel.tr.t("locationHelp"); Layout.fillWidth: true; wrapMode: Text.Wrap }
  component Coordinate: ColumnLayout {
    id: field
    required property string title
    required property int limit
    required property string key
    readonly property real value: Number(input.text.trim().replace(",","."))
    readonly property bool valid: /^[-+]?\d{1,3}([.,]\d{1,6})?$/.test(input.text.trim()) && Math.abs(value) <= limit
    Layout.fillWidth: true
    Label { text: field.title }
    Controls.TextField {
      id: input
      Layout.fillWidth: true
      maximumLength: 12
      Accessible.name: field.title
      color: Commons.Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.subtitle
      text: String(panel.manager.prefs.location?.[field.key] ?? "")
      background: Rectangle {
        color: Util.alpha(Commons.Color.menu.text,0.06)
        border.color: input.activeFocus ? Commons.Color.accent : Commons.Color.menu.border
        radius: Style.cornerRadius
      }
    }
  }
  RowLayout {
    Coordinate { id: lat; key: "lat"; limit: 90; title: panel.tr.t("latitude") }
    Coordinate { id: lon; key: "lon"; limit: 180; title: panel.tr.t("longitude") }
  }
  Flow {
    Layout.fillWidth: true
    Action {
      label: panel.tr.t("useLocation")
      enabled: lat.valid && lon.valid
      filled: true
      onTriggered: panel.manager.save({location:{lat:lat.value,lon:lon.value}})
    }
    Action {
      visible: !!panel.manager.prefs.location
      label: panel.tr.t("forget")
      onTriggered: panel.manager.save({location:null})
    }
  }
  Label {
    visible: !!panel.manager.prefs.location
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: panel.conditions.weather ? panel.tr.t("forecast").arg(panel.tr.t(panel.conditions.weather)) : panel.tr.t("offline")
  }
}
