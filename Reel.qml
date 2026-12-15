pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Item {
  id: reel
  property var shell
  property bool opened: false
  readonly property bool locked: {
    const revision = Commons.IpcRegistry.revision
    return Commons.IpcRegistry.handlerFor("lock")?.isLocked() === "true"
  }
  readonly property var prefs: file.custom || Model.initial()
  readonly property bool applied: Object.values(prefs.outputs).some(Model.assigned)
  readonly property var policy: Model.policy(prefs)
  IdleMonitor {
    id: idle
    enabled: reel.tracksWindows && reel.policy.idle > 0
    timeout: Math.max(1,reel.policy.idle)
    respectInhibitors: false
  }
  readonly property bool paused: (idle.enabled && idle.isIdle) || locked || (prefs.saver && UPower.onBattery)
  property alias conditions: context
  Conditions {
    id: context
    location: reel.prefs.location || null
    needed: reel.opened || Object.values(reel.prefs.outputs).some(o =>
        Object.keys(o.rules || {}).some(k => Model.periods.includes(k) || Model.skies.includes(k)))
  }
  property int sceneRetry: 0
  property alias sound: soundPolicy
  Sound {
    id: soundPolicy
    settings: reel.prefs.audio
    listening: !settings.mute && (reel.gallery?.previewAudio === true || reel.layers.some(d => d.audible))
  }
  property var rows: []
  property var index: ({})
  property string problem: ""
  property string engine: ""
  property string workshopStatus: ""
  property bool loading: false
  property var jobs: []
  property var busy: ({})
  property var progress: null
  property var displays: Quickshell.screens
  property alias strings: catalog
  readonly property var gallery: overlay.item?.content
  readonly property var layers: outputs.instances
  readonly property bool tracksWindows: layers.some(d => d.needsVisibility)
  readonly property string error: file.failed ? "stateError" : problem
  readonly property bool ready: file.ready
  onLockedChanged: if (locked) opened = false
  onOpenedChanged: {
    if (opened && ready) refresh()
    else if (!opened) retire.restart()
  }
  Timer {
    id: retire
    interval: 600
    onTriggered: {
      if (!reel.opened && reel.applied && worker.running && !reel.loading && !Object.keys(reel.busy).length)
        reel.send({standby:true})
    }
  }
  onReadyChanged: if (ready && (opened || applied)) start()
  onAppliedChanged: if (ready && applied && !worker.running) start()
  readonly property bool needed: opened || applied
  onNeededChanged: if (!needed) {
    worker.running = false
    rows = []
    index = ({})
    busy = ({})
    progress = null
  }
  ShellIpc {
    target: "foxems.wallpaper-reel"
    function open(): void { if (!reel.locked) reel.opened = true }
    function restore(): void { reel.restore() }
  }
  Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  StateFile {
    id: file
    path: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/wallpaper-reel.json"
    validate: Model.validate
  }
  function save(changes) { file.save(Object.assign({}, prefs, changes)) }
  function output(name) { return prefs.outputs[name] || {current:"", queue:[], minutes:0} }
  function setOutput(name, changes, styles) {
    if (!name) return
    const outputs = Object.assign({}, prefs.outputs)
    outputs[name] = Object.assign({}, output(name), changes)
    save({outputs, styles:styles || prefs.styles})
  }
  function apply(name, uid, style) {
    const styles = Object.assign({}, prefs.styles)
    styles[uid] = style
    setOutput(name, {current:uid}, styles)
    if (index[uid]?.kind === "scene") sceneRetry++
  }
  function assign(name,slot,uid,style) {
    if (!name || !slot) return
    const rules = Object.assign({},output(name).rules)
    const styles = Object.assign({},prefs.styles)
    if (uid) {
      rules[slot] = uid
      styles[uid] = style
    } else delete rules[slot]
    setOutput(name,{rules},styles)
  }
  function restore() {
    const outputs = Object.assign({}, prefs.outputs)
    for (const name in outputs) outputs[name] = {queue:outputs[name].queue, current:"", minutes:0}
    save({outputs})
  }
  function advance(name) {
    const uid = Model.next(output(name),index,prefs)
    if (uid) setOutput(name, {current:uid})
  }
  function start() {
    problem = ""
    loading = true
    worker.running = true
  }
  function send(data) { worker.write(JSON.stringify(data)+"\n") }
  function refresh() {
    if (!worker.running) { start(); return }
    loading = true
    problem = ""
    send({scan:prefs.steam})
  }
  function retry() {
    if (file.failed) {
      if (file.ready) file.flush()
      else { file.failed = false; file.reload() }
    } else refresh()
  }
  // One pending request per lane; discarded delegates never accumulate work.
  function pump() {
    if (!worker.running || loading) return
    for (const lane of ["play","inspect"]) {
      if (busy[lane] && !jobs.some(j => j && j.key === busy[lane]))
        send({cancel:busy[lane]})
    }
    // Put the inspector's poster ahead of off-screen grid thumbnails.
    const poster = gallery?.posterJob
    for (const j of poster?.key && !poster.result ? [poster].concat(jobs) : jobs) {
      if (!j || !j.key || j.result || j.waiting || busy[j.mode]) continue
      busy[j.mode] = j.key
      send({mode:j.mode, uid:j.row.uid, rev:j.row.rev, rate:j.rate, gpu:prefs.gpu === true, normalize:j.normalize, key:j.key})
    }
  }
  function accept(m) {
    if (m.error) { problem = m.error; loading = false }
    if (m.folder && Qt.openUrlExternally(m.folder)) opened = false
    if (m.rows) {
      engine = m.engine || ""
      workshopStatus = m.workshop || ""
      const map = {}
      for (const row of m.rows) map[row.uid] = row
      index = map
      rows = m.rows
      loading = false
      if (rows.length >= 10000) problem = "limit"
    }
    if (m.progress) {
      if (m.progress === busy.play) progress = m
      return
    }
    if (m.done) {
      if (progress?.progress === m.done.key) progress = null
      delete busy[m.done.mode]
      if (m.result) for (const j of jobs) if (j && j.key === m.done.key) j.response = m
    }
    if (!opened) retire.restart()
    Qt.callLater(pump)
  }
  Process {
    id: worker
    stdinEnabled: true
    command: ["python3","-I","-B",decodeURIComponent(String(Qt.resolvedUrl("library.py")).slice(7))]
    onStarted: reel.refresh()
    stdout: SplitParser { onRead: line => reel.accept(JSON.parse(line)) }
    onExited: {
      reel.busy = ({})
      reel.progress = null
      if (reel.needed && !running) { reel.loading = false; reel.problem = "workerError" }
    }
  }
  Timer {
    id: geometry
    interval: 120
    onTriggered: Hyprland.refreshToplevels()
  }
  Connections {
    target: reel.tracksWindows ? Hyprland : null
    function onRawEvent(event) {
      if (!reel.applied) return
      if (reel.policy.cover && ["openwindow","closewindow","movewindow","changefloatingmode","workspace","activewindowv2","resizewindow"].includes(event.name))
        geometry.restart()
      if (event.name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
      if (event.name === "dpms") Hyprland.refreshMonitors()
    }
  }
  Variants {
    id: outputs
    model: reel.applied ? reel.displays.filter(s => Model.assigned(reel.output(s.name))) : []
    Display { required property var modelData; outputScreen: modelData; manager: reel }
  }
  Loader {
    id: overlay
    active: reel.opened
    sourceComponent: GalleryWindow {
      id: window
      property alias content: panel
      shown: true
      Rectangle {
        anchors.fill: parent
        color: Commons.Color.menu.scrim
        MouseArea { anchors.fill: parent; onClicked: reel.opened = false }
        Gallery {
          id: panel
          manager: reel
          initialScreen: window.screen?.name || ""
          anchors.centerIn: parent
          width: Math.min(Style.space(1140),parent.width-Style.space(24))
          height: Math.min(Style.space(720),parent.height-Style.space(24))
        }
      }
    }
  }
}
