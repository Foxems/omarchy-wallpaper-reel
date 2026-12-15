pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import qs.Commons
import "Model.js" as Model

ColumnLayout {
  id: panel
  required property var host
  required property bool available
  readonly property var tr: host.tr
  readonly property var screen: host.manager.displays.find(s => s.name === host.target)
  readonly property string workspace: screen ? Model.workspaceKey(Hyprland.monitorFor(screen)?.activeWorkspace) : ""
  readonly property var rules: host.config.rules || {}
  property bool expanded: false
  Layout.fillWidth: true
  Action {
    Layout.fillWidth: true
    label: panel.tr.t("assignments")
    glyph: panel.expanded ? "" : ""
    filled: true
    onTriggered: panel.expanded = !panel.expanded
  }
  ColumnLayout {
    visible: panel.expanded
    Layout.fillWidth: true
    Label {
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      text: panel.tr.t("assignHelp")
    }
    Action {
      Layout.fillWidth: true
      enabled: !!panel.workspace && panel.available
      filled: true
      label: panel.workspace ? panel.tr.t("pinWorkspace").arg(panel.workspace.slice(3)) : panel.tr.t("noWorkspace")
      onTriggered: panel.host.pin(panel.workspace)
    }
    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("pinHelp") }
    Flow {
      Layout.fillWidth: true
      spacing: Style.space(4)
      Repeater {
        model: Model.variants
        Action {
          required property string modelData
          selected: !!panel.host.uid && panel.rules[modelData] === panel.host.uid
          enabled: panel.available
          label: panel.tr.t(modelData)
          filled: true
          onTriggered: panel.host.pin(modelData)
        }
      }
    }
    Action {
      label: panel.tr.t("schedule")
      onTriggered: { panel.host.section = "schedule"; panel.host.settings = true }
    }
    Repeater {
      model: Object.keys(panel.rules).sort()
      RowLayout {
        required property string modelData
        Layout.fillWidth: true
        Label {
          Layout.fillWidth: true
          text: (modelData.startsWith("ws:") ? panel.tr.t("ruleTitle").arg(modelData.slice(3))
                : panel.tr.t("slotTitle").arg(panel.tr.t(modelData))).arg(
                panel.host.manager.index[panel.rules[modelData]]?.title || panel.tr.t("missing"))
        }
        Action {
          label: ""
          Accessible.name: panel.tr.t("unpin")
          onTriggered: panel.host.manager.assign(panel.host.target,modelData,"",null)
        }
      }
    }
  }
}
