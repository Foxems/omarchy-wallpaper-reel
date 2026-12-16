import QtQuick
import Quickshell.Io
import "Model.js" as Model

Item {
  id: scene
  signal stagingFailed(string uid)
  required property var row
  required property var options
  required property string screenName
  required property bool paused
  required property bool allowed
  required property int retry
  onRetryChanged: if (failed) reconcile()
  required property int limit
  readonly property bool trusted: allowed && Model.sceneApproved(row,options)
  readonly property bool playing: renderer.running && !!request && renderer.startedFor === request
  readonly property bool failed: !!row && (!trusted || (!!request && failedFor === request))
  property string failedFor: ""
  readonly property string request: !trusted || paused || !screenName ? "" :
      JSON.stringify([row.uid,options.sceneRev,screenName,String(Math.min(limit || 60,options.fps || 60)),
                      JSON.stringify(options.values || {}),options.fit])
  function reconcile() {
    failedFor = ""
    if (renderer.running && renderer.startedFor !== request) renderer.running = false
    settle.restart()
  }
  onRequestChanged: reconcile()
  Component.onCompleted: reconcile()
  Timer {
    id: settle
    interval: 250
    onTriggered: {
      if (!scene.request || scene.failed) return
      if (renderer.running) {
        if (renderer.startedFor !== scene.request) restart()
        return
      }
      renderer.startedFor = scene.request
      renderer.command = ["python3","-I","-B",decodeURIComponent(String(Qt.resolvedUrl("library.py")).slice(7)),
                          "--scene"].concat(JSON.parse(scene.request))
      renderer.running = true
    }
  }
  Process {
    id: renderer
    property string startedFor: ""
    onExited: code => {
      if (startedFor === scene.request && code === 42) scene.stagingFailed(scene.row.uid)
      else if (startedFor === scene.request) scene.failedFor = startedFor
      else settle.restart()
    }
  }
}
