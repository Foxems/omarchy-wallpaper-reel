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
  readonly property var policy: Model.policy(manager.prefs,config.profile)
  readonly property string workspace: Model.workspaceKey(monitor?.activeWorkspace)
  readonly property var conditions: manager.conditions
  readonly property string current: Model.resolve(config,manager.index,
      [workspace].concat(Model.scheduled(config.rules,conditions.now),[conditions.weather,conditions.period,conditions.theme]),manager.prefs)
  readonly property var row: manager.index[current] || null
  readonly property var monitor: Hyprland.monitorFor(outputScreen)
  readonly property bool needsVisibility: row?.kind === "motion" || scene || config.minutes > 0 || !!config.reactive
  IdleMonitor {
    id: idle
    enabled: layer.needsVisibility && layer.policy.idle > 0
    timeout: Math.max(1,layer.policy.idle)
    respectInhibitors: false
  }
  property var clients: !needsVisibility || !monitor ? [] : Hyprland.toplevels.values
      .filter(t => Model.visibleClient(t,monitor))
      .map(t => t.lastIpcObject)
  readonly property var rules: Model.windowRules(clients,manager.prefs.apps)
  readonly property bool windowOpen: rules.normal
  readonly property real desktopGain: rules.mute ? 0 : windowOpen ? manager.sound.windowGain : manager.sound.gain
  readonly property bool fullscreen: clients.some(c => c.fullscreen >= 2)
  readonly property bool covered: fullscreen || (policy.cover &&
      (clients.some(c => c.fullscreen === 1) || Model.covered(monitor?.lastIpcObject,clients)))
  readonly property bool off: monitor?.lastIpcObject?.dpmsStatus === false
  readonly property string pauseReason: manager.pauseReason || (off ? "displayOff" : fullscreen ? "fullPause" :
      rules.pause ? "appPause" : covered ? "coveredPause" : windowOpen && manager.prefs.pauseOnWindow ? "windowPaused" :
      idle.enabled && idle.isIdle ? "idlePaused" : "")
  readonly property bool stopped: !!pauseReason
  readonly property bool released: (off || (policy.release && fullscreen)) && row?.kind === "motion"
  readonly property bool reactive: !!config.reactive && !stopped && !scene && surface.ready
  readonly property bool unfocused: manager.prefs.audio.focus && !!Hyprland.focusedMonitor && monitor !== Hyprland.focusedMonitor
  readonly property string soundReason: !surface.hasAudio ? "" :
      surface.silent ? "clipMuted" : manager.prefs.audio.mute || !manager.prefs.audio.master ? "masterMuted" :
      manager.gallery?.previewAudio ? "previewMuted" : unfocused ? "focusMuted" : rules.mute ? "appMuted" :
      windowOpen && manager.prefs.audio.windows === "silence" ? "windowMuted" :
      manager.sound.reduced && manager.prefs.audio.other === "silence" ? "otherMuted" :
      desktopGain < manager.prefs.audio.master/100 ? "lowered" : ""
  readonly property bool audible: surface.audible
  readonly property real measuredFps: surface.front.measuredFps
  readonly property string method: surface.front.result?.method || ""
  readonly property bool scene: row?.kind === "scene"
  readonly property bool failed: scene ? engine.failed : surface.failed
  readonly property string error: scene ? "sceneFailed" : surface.error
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
    onStagingFailed: uid => {
      layer.manager.sceneCheck(uid,"")
      if (layer.manager.gallery?.uid === uid) layer.manager.gallery.clearReview()
    }
    row: layer.scene ? layer.row : null
    options: layer.manager.prefs.styles[layer.current] || Model.defaults
    allowed: !!layer.manager.prefs.scenes && layer.manager.prefs.steam
    screenName: layer.connector
    paused: layer.stopped
    limit: layer.policy.cap
    retry: layer.manager.sceneRetry
  }
  Deck {
    id: surface
    anchors.fill: parent
    manager: layer.manager
    row: layer.released || layer.scene ? null : layer.row
    paused: layer.stopped
    gain: layer.desktopGain
    limit: layer.policy.cap
    effect: layer.config.transition || "crossfade"
    quiet: layer.manager.gallery?.previewAudio === true || layer.unfocused || layer.rules.mute ||
           (layer.windowOpen && layer.manager.prefs.audio.windows === "silence")
  }
  Rectangle {
    anchors.fill: parent
    visible: layer.reactive
    color: "white"
    opacity: visible ? Math.min(1,layer.manager.sound.peak)*0.16 : 0
  }
  Timer {
    interval: Math.max(1, layer.config.minutes)*60000
    running: layer.config.minutes > 0 && layer.current === layer.config.current && !layer.stopped && layer.config.queue.length > 0
    repeat: true
    onTriggered: layer.manager.advance(layer.connector)
  }
}
