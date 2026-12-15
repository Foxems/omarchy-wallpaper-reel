import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Services.Pipewire
import "Model.js" as Model

Item {
  id: sound
  required property var settings
  required property bool listening
  required property bool reactive
  readonly property real peak: meter.peak
  PwNodePeakMonitor {
    id: meter
    node: sound.reactive ? Pipewire.defaultAudioSink : null
    enabled: !!node
  }
  readonly property var devices: media.audioOutputs
  readonly property var device: devices.find(d => d.description === settings.device) || media.defaultAudioOutput
  MediaDevices { id: media }

  // Follow playback links, never microphone inputs or our own Qt audio output.
  readonly property var links: listening && settings.other !== "mix"
      ? Pipewire.links.values.filter(l => l?.source?.isStream && l.source.audio) : []
  PwObjectTracker { objects: sound.links.map(l => l.source).filter((n,i,nodes) => nodes.indexOf(n) === i) }
  readonly property bool competing: links.some(l => {
    const n = l?.source
    if (!n?.ready || l.state !== PwLinkState.Active || n.audio?.muted || !n.audio?.volume) return false
    const pid = n.properties["application.process.id"]
    return !!pid && String(pid) !== String(Quickshell.processId)
  })
  property bool reduced: false
  onCompetingChanged: {
    resume.stop()
    if (competing) reduced = true
    else resume.restart()
  }
  Timer { id: resume; interval: 900; onTriggered: sound.reduced = false }
  readonly property real gain: Model.audioGain(settings,reduced,false)
  readonly property real windowGain: Model.audioGain(settings,reduced,true)
}
