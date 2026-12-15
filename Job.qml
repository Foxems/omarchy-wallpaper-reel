import QtQuick

QtObject {
  id: job
  required property var manager
  required property var row
  property string mode: "play"
  property int rate: 0
  property bool normalize: false
  property bool rebuild: false
  readonly property string key: row && (mode === "thumb" || ["motion","still"].includes(row.kind))
      ? [mode,row.uid,row.rev,rate,normalize].join(":") : ""
  property var response: null
  readonly property var result: response?.done.key === key ? response.result : null
  readonly property bool waiting: delay.running
  property Timer delay: Timer {
    interval: 35
    onTriggered: if (job.manager) Qt.callLater(job.manager.pump)
  }
  onKeyChanged: {
    rebuild = false
    response = null
    // Coalesce arrow-key scrubbing. A deliberate Play or Apply starts immediately.
    if (mode === "inspect" && key) delay.restart()
    else delay.stop()
    if (manager) Qt.callLater(manager.pump)
  }
  Component.onCompleted: {
    manager.jobs.push(job)
    Qt.callLater(manager.pump)
  }
  Component.onDestruction: if (manager) {
    manager.jobs = manager.jobs.filter(j => j && j !== job)
    if (mode !== "thumb") Qt.callLater(manager.pump)
  }
}
