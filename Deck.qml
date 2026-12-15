pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "Model.js" as Model

// Keep the outgoing frame paused until the replacement paints. A third
// selection during preparation replaces the pending request, not the frame.
Item {
  id: deck
  required property var manager
  required property var row
  required property bool paused
  required property bool quiet
  required property real gain
  required property int limit
  required property string effect
  property var front: first
  readonly property var pending: front === first ? second : first
  readonly property bool ready: !!row && front.row?.uid === row.uid && front.ready
  readonly property bool failed: !!row && (front.row?.uid === row.uid ? front.failed : pending.failed)
  readonly property string error: (front.failed ? front : pending).result?.reason || "broken"
  readonly property bool hasAudio: ready && front.movie && !!front.result?.audio
  readonly property bool silent: front.options.muted || !front.options.volume
  readonly property bool audible: hasAudio && !silent && !paused && !quiet

  component Slot: Surface {
    anchors.fill: parent
    manager: deck.manager
    row: null
    options: manager.prefs.styles[row?.uid] || Model.defaults
    paused: deck.paused || deck.front !== this || row?.uid !== deck.row?.uid
    quiet: deck.quiet
    gain: deck.gain
    limit: deck.limit
    onReadyChanged: if (ready) Qt.callLater(deck.present)
    onFailedChanged: if (failed && deck.pending === this) deck.front.row = null
  }
  Slot { id: first }
  Slot { id: second; opacity: 0 }
  function present() {
    if (!row || !pending.ready || pending.row?.uid !== row.uid || front.row?.uid === row.uid) return
    const next = pending
    next.z = 1
    front.z = 0
    front = next
    if (effect === "instant" || !Style.duration(180)) clearPending()
    else {
      fade.target = front
      if (effect === "blackFade") {
        outgoing.target = pending
        throughBlack.restart()
      } else fade.restart()
    }
  }
  Rectangle { anchors.fill: parent; z: -1; color: "black"; visible: throughBlack.running || (fade.running && deck.effect === "blackFade") }
  SequentialAnimation {
    id: throughBlack
    NumberAnimation { id: outgoing; property: "opacity"; to: 0; duration: Style.duration(110); easing.type: Easing.OutCubic }
    ScriptAction { script: fade.restart() }
  }
  NumberAnimation {
    id: fade
    property: "opacity"
    from: 0
    to: 1
    duration: Style.duration(180)
    easing.type: Easing.OutCubic
    onFinished: deck.clearPending()
  }
  function clearPending() {
    pending.row = null
    pending.opacity = 0
    front.opacity = 1
  }
  function switchToRow() {
    if (row && front.row?.uid === row.uid) {
      front.row = row
      if (!fade.running && !throughBlack.running) clearPending()
      return
    }
    throughBlack.stop()
    fade.stop()
    clearPending()
    if (!row || !front.ready || paused) front.row = row
    else pending.row = row
  }
  onRowChanged: Qt.callLater(switchToRow)
  Component.onCompleted: Qt.callLater(switchToRow)
}
