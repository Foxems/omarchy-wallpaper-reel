pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtMultimedia
import "Model.js" as Model

Item {
  id: frame
  required property var manager
  required property var row
  required property var options
  // The gallery can frame a poster without starting a full video job.
  property bool loadMovie: true
  property var poster: null
  property var dimensions: null
  readonly property string jobKey: request.key
  readonly property bool showingPoster: movie && !ready && !!poster?.url
  property bool quiet: false
  property bool paused: false
  readonly property bool movie: row?.kind === "motion"
  // A gallery probe can supply the playable source itself. The desktop
  // still requests its own rate so a preview never changes a saved FPS cap.
  property string rejected: ""
  readonly property bool normalize: !!row && rejected === row.rev
  readonly property bool directPreview: movie && loadMovie && !normalize && dimensions?.method === "direct"
  readonly property var result: directPreview ? dimensions : request.result
  readonly property bool failed: !!result?.failed || !!content.item?.failed
  readonly property bool ready: !!result?.url && !!content.item?.ready
  readonly property bool panX: Math.abs(content.width-width) > 1
  readonly property bool panY: Math.abs(content.height-height) > 1
  clip: true
  // Bound the effect texture to the display, not a zoomed panorama.
  layer.enabled: options.brightness !== 0 || options.saturation !== 0
  layer.effect: MultiEffect {
    brightness: frame.options.brightness/100
    saturation: frame.options.saturation/100
  }
  Job {
    id: request
    manager: frame.manager
    row: frame.directPreview || (frame.movie && !frame.loadMovie) ? null : frame.row
    normalize: frame.normalize
    rate: frame.movie ? Model.rate(frame.options,frame.manager.policy.cap) : 0
  }
  Rectangle { anchors.fill: parent; color: "black"; visible: frame.ready || frame.showingPoster }
  Image {
    x: content.x
    y: content.y
    width: content.width
    height: content.height
    asynchronous: true
    source: frame.showingPoster ? frame.poster.url : ""
    fillMode: Image.PreserveAspectCrop
  }
  Loader {
    id: content
    active: !!frame.result?.url
    // Switch component only with the matching decoded media, never with a
    // new selection while the previous request is still being retired.
    sourceComponent: !active ? null : frame.movie ? moving : still
    readonly property var sizeInfo: frame.dimensions || frame.result || frame.poster
    readonly property real ratio: sizeInfo?.width / sizeInfo?.height || 1
    readonly property real base: frame.options.fit === "cover" ? Math.max(frame.width,frame.height*ratio)
        : frame.options.fit === "fit" ? Math.min(frame.width,frame.height*ratio) : frame.width
    width: base*frame.options.zoom/100
    height: frame.options.fit === "stretch" ? frame.height*frame.options.zoom/100 : width/ratio
    x: (frame.width-width)*frame.options.x/100
    y: (frame.height-height)*frame.options.y/100
  }
  Component {
    id: still
    Image {
      source: frame.result?.url || ""
      asynchronous: true
      cache: false
      sourceSize.width: Math.min(frame.result?.width || 1,Math.ceil(width*Screen.devicePixelRatio))
      readonly property bool ready: status === Image.Ready
      readonly property bool failed: status === Image.Error
    }
  }
  Component {
    id: moving
    VideoOutput {
      id: output
      fillMode: VideoOutput.Stretch
      // Metadata alone does not mean that Qt has presented a frame.
      readonly property bool ready: sourceRect.width > 0 && player.hasVideo && !failed
      readonly property bool failed: player.error !== MediaPlayer.NoError
      MediaPlayer {
        id: player
        source: frame.movie ? frame.result?.url || "" : ""
        onErrorOccurred: {
          if (frame.row && (frame.result?.method === "direct" || frame.result?.method === "copy"))
            frame.rejected = frame.row.rev
        }
        videoOutput: output
        loops: MediaPlayer.Infinite
        playbackRate: frame.options.speed/100
        readonly property bool wantsAudio: !!frame.result?.audio && !frame.options.muted && !frame.quiet &&
            !frame.manager.prefs.audio.mute && frame.options.volume > 0 && frame.manager.prefs.audio.master > 0
        function syncTrack() {
          if (!audioTracks.length) return
          const track = wantsAudio ? 0 : -1
          if (activeAudioTrack !== track) activeAudioTrack = track
        }
        onWantsAudioChanged: syncTrack()
        audioOutput: AudioOutput {
          device: frame.manager.sound.device
          muted: frame.options.muted || frame.paused || frame.quiet || !frame.manager.sound.gain
          volume: frame.options.volume/100 * frame.manager.sound.gain
        }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.LoadedMedia) {
          syncTrack()
          if (frame.paused) pause()
          else play()
        }
      }
      Connections {
        target: frame
        function onPausedChanged() { if (frame.paused) player.pause(); else player.play() }
      }
    }
  }
}
