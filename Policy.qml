pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

ColumnLayout {
  id: panel
  required property var manager
  readonly property var tr: manager.strings
  readonly property var prefs: manager.prefs
  readonly property var policy: manager.policy
  function change(key, value) {
    const options = Object.assign({}, policy)
    options[key] = value
    manager.save({custom:options})
  }
  Label { text: panel.tr.t("performanceTitle"); font.bold: true }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Action {
      filled: true
      selected: panel.manager.manualPause
      label: panel.tr.t(selected ? "resumeAll" : "pauseAll")
      onTriggered: panel.manager.manualPause = !selected
    }
    Action {
      label: (selected ? "  " : "")+panel.tr.t("windowPause")
      selected: panel.prefs.pauseOnWindow === true
      onTriggered: panel.manager.save({pauseOnWindow:!selected})
    }
  }
  Action {
    label: (selected ? "  " : "")+panel.tr.t("autoplay")
    selected: panel.prefs.autoplay !== false
    onTriggered: panel.manager.save({autoplay:!selected})
  }
  Action {
    label: (selected ? "  " : "")+panel.tr.t("gpuEncode")
    selected: panel.prefs.gpu === true
    onTriggered: panel.manager.save({gpu:!selected})
  }
  Label {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: panel.tr.t("gpuHint")
  }
  Process {
    id: diagnostic
    property string status: ""
    command: ["python3","-I","-B",decodeURIComponent(String(Qt.resolvedUrl("decoder.py")).slice(7))]
    stdout: SplitParser { onRead: line => diagnostic.status = line }
    onExited: code => { if (code) status = "unconfirmed" }
  }
  Action {
    enabled: !diagnostic.running && panel.manager.layers.some(d => d.row?.kind === "motion" && d.prepared && !d.stopped)
    filled: true
    label: panel.tr.t(diagnostic.running ? "sampling" : "checkVideo")
    onTriggered: diagnostic.running = true
  }
  Label {
    visible: !!diagnostic.status && !diagnostic.running
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: diagnostic.status ? panel.tr.t(diagnostic.status) : ""
  }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: ["eco","balanced","performance","custom"]
      Action {
        required property string modelData
        label: panel.tr.t(modelData)
        selected: panel.prefs.profile === modelData
        onTriggered: panel.manager.save({profile:modelData})
      }
    }
  }
  Label {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: panel.tr.t(panel.prefs.profile+"Info")
  }
  Flow {
    visible: panel.prefs.profile === "custom"
    Layout.fillWidth: true
    spacing: Style.space(4)
    Action {
      filled: true
      label: panel.policy.cap ? panel.policy.cap+" FPS" : panel.tr.t("source")
      onTriggered: {
        const choices = [0,15,24,30,60]
        panel.change("cap",choices[(choices.indexOf(panel.policy.cap)+1)%choices.length])
      }
    }
    Action {
      filled: true
      label: panel.policy.idle ? panel.tr.t("idleTime").arg(panel.policy.idle/60) : panel.tr.t("noIdle")
      onTriggered: {
        const choices = [0,60,300,900]
        panel.change("idle",choices[(choices.indexOf(panel.policy.idle)+1)%choices.length])
      }
    }
    Action {
      label: panel.tr.t("coverPause")
      selected: panel.policy.cover
      onTriggered: panel.change("cover",!selected)
    }
    Action {
      label: panel.tr.t("release")
      selected: panel.policy.release
      onTriggered: panel.change("release",!selected)
    }
  }
}
