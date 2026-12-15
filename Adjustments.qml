pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

ColumnLayout {
  id: controls
  required property var host
  required property bool motion
  required property bool audio
  required property bool canPanX
  required property bool canPanY
  spacing: Style.space(6)
  RowLayout {
    visible: controls.motion
    Label { Layout.fillWidth: true; text: "FPS" }
    Action {
      label: controls.host.draft.fps ? String(controls.host.draft.fps) : controls.host.tr.t("source")
      filled: true
      onTriggered: {
        const rates = [0,15,24,30,60]
        controls.host.adjust("fps",rates[(rates.indexOf(controls.host.draft.fps)+1)%rates.length])
      }
    }
  }
  Action {
    visible: controls.audio
    label: controls.host.tr.t(controls.host.draft.muted ? "unmute" : "mute")
    filled: true
    onTriggered: controls.host.adjust("muted",!controls.host.draft.muted)
  }
  Repeater {
    model: [["speed",50,200,25],["volume",0,100,1],["zoom",100,200,1],["x",0,100,1],
            ["y",0,100,1],["brightness",-50,50,1],["saturation",-100,100,1]]
    ColumnLayout {
      id: field
      required property var modelData
      readonly property string key: modelData[0]
      visible: key === "speed" ? controls.motion : key === "volume" ? controls.audio :
          key === "x" ? controls.canPanX : key === "y" ? controls.canPanY : true
      Layout.fillWidth: true
      spacing: 0
      RowLayout {
        Label { text: controls.host.tr.t(field.key); Layout.fillWidth: true }
        Label { text: Math.round(slider.liveValue)+"%" }
      }
      PanelSlider {
        id: slider
        Layout.fillWidth: true
        activeFocusOnTab: true
        trackColor: Util.alpha(Commons.Color.menu.text,0.18)
        fillColor: Commons.Color.accent
        knobColor: activeFocus ? Commons.Color.accent : Commons.Color.menu.text
        minimum: field.modelData[1]
        maximum: field.modelData[2]
        step: field.modelData[3]
        integer: true
        value: controls.host.draft[field.key]
        onReleased: v => controls.host.adjust(field.key,Math.round(v))
        Keys.onLeftPressed: controls.host.adjust(field.key,Math.max(minimum,value-step))
        Keys.onRightPressed: controls.host.adjust(field.key,Math.min(maximum,value+step))
      }
    }
  }
}
