import QtQuick
import Quickshell
import qs.Commons
import "plugin" as Plugin

ShellRoot {
  id: host
  Plugin.Reel { id: service }
  property bool locked: false
  property string output: Object.keys(service.prefs.outputs)[0] || ""
  property var desktop: service.layers.find(d => d.connector === output)
  ShellIpc {
    target: "lock"
    function isLocked(): string { return host.locked ? "true" : "false" }
  }
  Timer {
    id: timer
    running: true
    interval: 1200
    repeat: true
    property int step: 0
    property int attempts: 0
    onTriggered: {
      if (step === 0 && !host.desktop?.prepared && ++attempts < 4) return
      if (step < 4 && (!host.desktop?.prepared || service.gallery))
        throw Error("session restore: "+JSON.stringify([step, service.error, service.ready, service.applied, service.loading,
          service.rows.length,host.output,service.layers.map(l=>[l.connector,l.prepared,l.failed,l.row?.title]),
          service.busy, service.jobs.map(j=>[j.key,j.waiting,j.result])]))
      switch (step++) {
      case 0:
        if (service.layers.length !== 1 || !service.tracksWindows || host.desktop.row.kind !== "motion") throw Error("movie")
        console.log("sample playing")
        interval = 5500
        break
      case 1: host.locked = true; interval = 1200; break
      case 2:
        if (!host.desktop.stopped) throw Error("lock")
        console.log("sample paused")
        interval = 5500
        break
      case 3:
        host.desktop.clients = [{fullscreen:2,hidden:false,mapped:true}]
        host.locked = false
        interval = 1200
        break
      case 4:
        if (!host.desktop.released || host.desktop.prepared || service.jobs.some(j => j.key))
          throw Error("fullscreen unload")
        console.log("sample fullscreen")
        interval = 5500
        break
      case 5:
        host.desktop.clients = []
        service.advance(host.output)
        interval = 1200
        break
      case 6:
        if (service.tracksWindows || !host.desktop.prepared || host.desktop.row.kind !== "still" || host.desktop.stopped) throw Error("still")
        console.log("sample still")
        interval = 5500
        break
      case 7: service.restore(); interval = 1200; break
      case 8:
        if (service.applied || service.layers.length || service.jobs.length) throw Error("cleanup")
        console.log("sample native")
        interval = 5500
        break
      case 9: Qt.quit(); break
      }
    }
  }
}
