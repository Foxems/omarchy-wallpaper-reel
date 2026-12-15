pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

ColumnLayout {
  id: panel
  required property var host
  function setField(name, value) {
    const values = Object.assign({},host.draft.values)
    values[name] = value
    host.adjust("values",values)
  }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.host.tr.t("sceneHelp") }
  RowLayout {
    Label { Layout.fillWidth: true; text: "FPS" }
    Action {
      filled: true
      label: panel.host.draft.fps ? String(panel.host.draft.fps) : panel.host.tr.t("source")
      onTriggered: {
        const choices = [0,15,24,30,60]
        panel.host.adjust("fps",choices[(choices.indexOf(panel.host.draft.fps)+1)%choices.length])
      }
    }
  }
  Repeater {
    model: panel.host.selected?.fields || []
    ColumnLayout {
      id: field
      required property var modelData
      readonly property var value: panel.host.draft.values?.[modelData.name] ?? modelData.value
      readonly property bool toggle: typeof modelData.value === "boolean"
      readonly property var choices: modelData.choices || []
      Layout.fillWidth: true
      Action {
        visible: field.toggle
        Layout.fillWidth: true
        selected: !!field.value
        label: field.modelData.name
        onTriggered: panel.setField(field.modelData.name,!field.value)
      }
      Action {
        visible: field.choices.length > 0
        Layout.fillWidth: true
        filled: true
        label: field.modelData.name+"   "+Commons.I18n.formatNumber(Number(field.value))
        onTriggered: panel.setField(field.modelData.name,field.choices[(field.choices.indexOf(field.value)+1)%field.choices.length])
      }
      Label {
        visible: !field.toggle && !field.choices.length
        Layout.fillWidth: true
        text: field.modelData.name+"   "+Commons.I18n.formatNumber(field.value,2)
      }
      PanelSlider {
        visible: !field.toggle && !field.choices.length
        Layout.fillWidth: true
        minimum: field.modelData.low ?? 0
        maximum: field.modelData.high ?? 1
        step: (maximum-minimum)/100
        value: Number(field.value)
        trackColor: Util.alpha(Commons.Color.menu.text,0.18)
        fillColor: Commons.Color.accent
        knobColor: Commons.Color.menu.text
        onReleased: v => panel.setField(field.modelData.name,Math.max(minimum,Math.min(maximum,v)))
      }
    }
  }
  Action {
    visible: Object.keys(panel.host.draft.values || {}).length > 0
    label: panel.host.tr.t("resetScene")
    onTriggered: panel.host.adjust("values",{})
  }
}
