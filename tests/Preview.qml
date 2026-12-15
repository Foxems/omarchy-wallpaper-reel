import QtQuick
import Quickshell
import "plugin" as Plugin

// Run in a private shell and report only timings, never filenames or artwork.
ShellRoot {
  id: host
  Plugin.Reel {
    id: service
    Component.onCompleted: opened = true
  }
  readonly property var gallery: service.gallery
  property var ids: []
  property int index: 0
  property double started: 0
  property bool timing: false
  property bool warm: false

  Timer {
    id: choose
    interval: 120
    running: true
    onTriggered: {
      if (!host.gallery || !service.ready || service.loading || !service.rows.length) { restart(); return }
      if (!host.ids.length) {
        host.ids = host.gallery.results.filter(r => r.kind === "motion" && r.ext === "MP4").map(r => r.uid)
        if (!host.ids.length) throw Error("No MP4s")
      }
      host.started = Date.now()
      host.timing = true
      host.gallery.select(host.gallery.results.findIndex(r => r.uid === host.ids[host.index]))
      timeout.restart()
    }
  }
  Timer {
    id: timeout
    interval: 30000
    onTriggered: { throw Error("MP4 did not start at index "+host.index) }
  }
  Connections {
    target: host.gallery || null
    function onPreviewReadyChanged() {
      if (!host.timing || !host.gallery.previewReady || host.gallery.uid !== host.ids[host.index]) return
      host.timing = false
      timeout.stop()
      if (host.gallery.details.url || !host.gallery.sampling) throw Error("expected isolated preview")
      console.log("first frame",host.warm ? "repeat" : "first",host.index,Date.now()-host.started)
      dwell.start()
    }
  }
  Timer {
    id: dwell
    interval: 300
    onTriggered: {
      host.gallery.stopPreview()
      if (++host.index === host.ids.length) {
        if (host.warm) {
          console.log("Preview passed")
          Qt.quit()
          return
        }
        host.index = 0
        host.warm = true
      }
      choose.restart()
    }
  }
}
