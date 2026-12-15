pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "Model.js" as Model

PanelWindow {
  id: layer
  required property var manager
  required property var outputScreen
  screen: outputScreen
  readonly property string connector: outputScreen?.name || ""
  readonly property var config: manager.output(connector)
  readonly property var row: manager.index[config.current] || null
  readonly property var monitor: Hyprland.monitorFor(outputScreen)
  readonly property bool covered: Hyprland.toplevels.values.some(t =>
      t.workspace && t.workspace.id === monitor?.activeWorkspace?.id && t.lastIpcObject?.fullscreen >= 2)
  readonly property bool stopped: manager.paused || covered || monitor?.lastIpcObject?.dpmsStatus === false
  readonly property bool failed: surface.failed
  readonly property bool prepared: surface.ready
  visible: !!connector && !!row && row.kind !== "unsupported" && !surface.failed
  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  mask: Region {}
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "wallpaper-reel"
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  Surface {
    id: surface
    anchors.fill: parent
    manager: layer.manager
    row: layer.row
    options: manager.prefs.styles[layer.config.current] || Model.defaults
    paused: layer.stopped
  }
  Timer {
    interval: Math.max(1, layer.config.minutes)*60000
    running: layer.config.minutes > 0 && !layer.stopped && layer.config.queue.length > 0
    repeat: true
    onTriggered: layer.manager.advance(layer.connector)
  }
}
