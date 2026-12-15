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
  readonly property string workspace: Model.workspaceKey(monitor?.activeWorkspace)
  readonly property var conditions: manager.conditions
  readonly property string current: Model.resolve(config,manager.index,
      [workspace,conditions.weather,conditions.period,conditions.theme],manager.prefs)
  readonly property var row: manager.index[current] || null
  readonly property var monitor: Hyprland.monitorFor(outputScreen)
  readonly property bool needsVisibility: row?.kind === "motion" || scene || config.minutes > 0
  property var clients: !needsVisibility || !monitor ? [] : Hyprland.toplevels.values
      .filter(t => t.workspace && t.workspace.id === monitor.activeWorkspace?.id)
      .map(t => t.lastIpcObject)
  readonly property bool fullscreen: clients.some(c => c && !c.hidden && c.fullscreen >= 2)
  readonly property bool covered: fullscreen || (manager.policy.cover &&
      (clients.some(c => c && !c.hidden && c.fullscreen === 1) || Model.covered(monitor?.lastIpcObject,clients)))
  readonly property bool off: monitor?.lastIpcObject?.dpmsStatus === false
  readonly property bool stopped: manager.paused || covered || off
  readonly property bool released: manager.policy.release && (fullscreen || off) && row?.kind === "motion"
  readonly property bool audible: surface.audible
  readonly property bool scene: row?.kind === "scene"
  readonly property bool failed: scene ? engine.failed : surface.failed
  readonly property bool prepared: scene ? engine.playing : surface.ready
  visible: !scene && !released && !!connector && !!row && row.kind !== "unsupported" && !surface.failed
  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  mask: Region {}
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "wallpaper-reel"
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  ScenePlayer {
    id: engine
    row: layer.scene ? layer.row : null
    options: layer.manager.prefs.styles[layer.current] || Model.defaults
    allowed: !!layer.manager.prefs.scenes && layer.manager.prefs.steam
    screenName: layer.connector
    paused: layer.stopped
    limit: layer.manager.policy.cap
    retry: layer.manager.sceneRetry
  }
  Deck {
    id: surface
    anchors.fill: parent
    manager: layer.manager
    row: layer.released || layer.scene ? null : layer.row
    paused: layer.stopped
    quiet: layer.manager.gallery?.previewAudio === true ||
           (layer.manager.prefs.audio.focus && !!Hyprland.focusedMonitor && layer.monitor !== Hyprland.focusedMonitor)
  }
  Timer {
    interval: Math.max(1, layer.config.minutes)*60000
    running: layer.config.minutes > 0 && layer.current === layer.config.current && !layer.stopped && layer.config.queue.length > 0
    repeat: true
    onTriggered: layer.manager.advance(layer.connector)
  }
}
