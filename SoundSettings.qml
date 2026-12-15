pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

ColumnLayout {
  id: panel
  required property var manager
  readonly property var audio: manager.prefs.audio
  readonly property var tr: manager.strings
  function save(changes) { manager.save({audio:Object.assign({},audio,changes)}) }
  Label { text: panel.tr.t("master").arg(Commons.I18n.formatNumber(panel.audio.master)); font.bold: true }
  PanelSlider {
    Layout.fillWidth: true
    trackColor: Util.alpha(Commons.Color.menu.text,0.18)
    fillColor: Commons.Color.accent
    knobColor: Commons.Color.menu.text
    minimum: 0
    maximum: 100
    integer: true
    step: 1
    value: panel.audio.master
    onReleased: v => panel.save({master:Math.round(v)})
  }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Action {
      label: panel.tr.t("muteAll")
      selected: panel.audio.mute
      onTriggered: panel.save({mute:!selected})
    }
    Action {
      label: panel.tr.t("focusAudio")
      selected: panel.audio.focus
      onTriggered: panel.save({focus:!selected})
    }
  }
  component AudioRule: Flow {
    id: rule
    required property string setting
    Layout.fillWidth: true
    spacing: Style.space(4)
    Repeater {
      model: ["mix","duck","silence"]
      Action {
        required property string modelData
        label: panel.tr.t(modelData)
        selected: panel.audio[rule.setting] === modelData
        onTriggered: panel.save({[rule.setting]:modelData})
      }
    }
  }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("windowAudio") }
  AudioRule { setting: "windows" }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("otherAudio") }
  AudioRule { setting: "other" }
  Label { Layout.fillWidth: true; text: panel.tr.t("device") }
  Action {
    Layout.fillWidth: true
    label: panel.audio.device && panel.manager.sound.device.description === panel.audio.device
           ? panel.audio.device : panel.tr.t("systemOutput")
    filled: true
    onTriggered: {
      const names = [""].concat(panel.manager.sound.devices.map(d => d.description).filter(n => n && n.length <= 512))
      panel.save({device:names[(names.indexOf(panel.audio.device)+1)%names.length]})
    }
  }
  Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.tr.t("audioHelp") }
}
