pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import "Model.js" as Model

ColumnLayout {
  id: panel
  required property var host
  readonly property var tr: host.tr
  readonly property var manager: host.manager
  readonly property var config: host.config
  readonly property var apps: manager.prefs.apps || []
  property string mode: "pauseApp"
  function change(values) { manager.setOutput(host.target,values) }
  function setRule(name,action) {
    const next = apps.filter(a => a.name !== name)
    if (action) next.push({name,mode:action})
    manager.save({apps:next})
  }
  Action {
    filled: true
    enabled: panel.host.names.length > 1
    label: panel.tr.t("displayName").arg(panel.host.target)
    onTriggered: panel.host.monitor = panel.host.names[(panel.host.names.indexOf(panel.host.target)+1)%panel.host.names.length]
  }
  Label { text: panel.tr.t("performanceTitle"); font.bold: true }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: ["global","eco","balanced","performance","custom"]
      Action {
        required property string modelData
        label: panel.tr.t(modelData)
        selected: (panel.config.profile || "global") === modelData
        onTriggered: panel.change({profile:modelData})
      }
    }
  }
  Label { text: panel.tr.t("transitions"); font.bold: true }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: Model.transitions
      Action {
        required property string modelData
        label: panel.tr.t(modelData)
        selected: (panel.config.transition || "crossfade") === modelData
        onTriggered: panel.change({transition:modelData})
      }
    }
  }
  Action {
    selected: !!panel.config.reactive
    label: panel.tr.t("reactive")
    onTriggered: panel.change({reactive:!selected})
  }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("pulseHelp") }
  Label { text: panel.tr.t("appRules"); font.bold: true }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("appHelp") }
  RowLayout {
    RuleInput { id: input; placeholderText: panel.tr.t("appClass") }
    Action {
      filled: true
      enabled: panel.manager.appNames.length > 0
      label: panel.tr.t("runningApp")
      onTriggered: {
        const names = panel.manager.appNames
        input.text = names[(names.indexOf(input.text)+1)%names.length]
      }
    }
  }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: Model.appModes
      Action {
        required property string modelData
        label: panel.tr.t(modelData)
        selected: panel.mode === modelData
        onTriggered: panel.mode = modelData
      }
    }
    Action {
      filled: true
      label: panel.tr.t("saveRule")
      enabled: Model.validApp(input.text.trim()) && (panel.apps.length < 64 || panel.apps.some(a => a.name === input.text.trim()))
      onTriggered: { panel.setRule(input.text.trim(),panel.mode); input.clear() }
    }
  }
  Repeater {
    model: panel.apps
    RowLayout {
      id: app
      required property var modelData
      Layout.fillWidth: true
      Label { Layout.fillWidth: true; text: app.modelData.name }
      Action {
        label: panel.tr.t(app.modelData.mode)
        onTriggered: panel.setRule(app.modelData.name,Model.appModes[(Model.appModes.indexOf(app.modelData.mode)+1)%Model.appModes.length])
      }
      Action { label: ""; Accessible.name: panel.tr.t("unpin"); onTriggered: panel.setRule(app.modelData.name,"") }
    }
  }
}
