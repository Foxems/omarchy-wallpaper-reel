pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

Rectangle {
  id: gallery
  required property var manager
  property string initialScreen: ""
  readonly property var tr: manager.strings
  readonly property var ink: Commons.Color.menu
  readonly property int gap: Style.space(12)
  readonly property bool narrow: width < Style.space(800)
  property bool detail: false
  property bool settings: false
  property string section: "playback"
  onSectionChanged: settingsScroll.contentY = 0
  property string filter: "all"
  property bool newest: false
  property string chosen: ""
  property string monitor: ""
  property var names: manager.displays.map(s => s.name)
  readonly property string target: names.includes(monitor) ? monitor : names.includes(initialScreen) ? initialScreen : names[0] || ""
  readonly property var config: manager.output(target)
  readonly property var results: {
    const q = search.text.trim().toLowerCase()
    const stars = manager.prefs.stars
    const rows = filter === "queue" ? config.queue.map(k => manager.index[k]).filter(Boolean) : manager.rows
    const matches = rows.filter(r => (filter === "all" || filter === "queue" || filter === r.kind
        || filter === r.origin || (filter === "stars" && stars.includes(r.uid)))
        && (r.title+" "+r.ext).toLowerCase().includes(q))
    return filter === "queue" ? matches : matches.sort((a,b) =>
        (newest ? b.modified-a.modified : 0) || a.title.localeCompare(b.title))
  }
  readonly property string workshopHint: manager.prefs.steam && !manager.loading && !manager.error
      ? manager.workshopStatus : ""
  readonly property var selected: results.find(r => r.uid === chosen) || results.find(r => r.uid === current) || results[0] || null
  readonly property string uid: selected?.uid || ""
  readonly property bool favorite: manager.prefs.stars.includes(uid)
  readonly property bool queued: config.queue.includes(uid)
  readonly property string current: desktop?.current || config.current
  readonly property var active: manager.index[current]
  readonly property var desktop: manager.layers.find(l => l.connector === target)
  property var draft: Model.defaults
  property bool preview: false
  property alias posterJob: projectPoster
  property string autoUid: ""
  property bool sampling: false
  readonly property bool inspectorVisible: !settings && (!narrow || detail)
  readonly property bool requested: preview && inspectorVisible && !!inspection.result?.width
  readonly property bool previewReady: view.movie && view.ready
  function stopPreview() {
    autoUid = ""
    sampling = false
    preview = false
  }
  function togglePreview() {
    if (preview) stopPreview()
    else {
      autoUid = ""
      sampling = false
      preview = true
    }
  }
  function startSample() {
    if (!uid || autoUid !== uid || !inspectorVisible || !inspection.result?.width) return
    autoUid = ""
    sampling = true
    preview = true
  }
  onInspectorVisibleChanged: {
    if (!inspectorVisible) stopPreview()
    else startSample()
  }
  Timer {
    running: gallery.sampling && gallery.previewReady
    interval: 15000
    onTriggered: gallery.stopPreview()
  }
  readonly property var details: view.movie ? inspection.result : view.result
  readonly property bool canUse: view.movie ? !!details?.width && !view.failed : view.ready
  readonly property bool converting: !!manager.progress && manager.progress.progress === view.jobKey
  readonly property bool loadingMovie: view.movie && requested && !view.ready && !view.failed
  readonly property bool previewAudio: preview && !sampling && !view.paused && view.ready &&
      !!view.result?.audio && !draft.muted && draft.volume > 0
  property alias automatic: automatic
  function showAssignments() {
    scroll.contentY = Math.max(0,Math.min(automatic.y,scroll.contentHeight-scroll.height))
  }
  property bool advanced: false
  readonly property bool scene: selected?.kind === "scene"
  readonly property bool sceneEnabled: scene && !!manager.prefs.scenes && manager.prefs.steam
  property string checkedRevision: ""
  property bool invalidScene: false
  readonly property bool sceneReady: sceneEnabled && Model.sceneDigest(checkedRevision)
  function verifyScene() {
    if (!sceneEnabled || verifier.running) return
    invalidScene = false
    verifier.pending = uid
    verifier.command = ["python3","-I","-B",decodeURIComponent(String(Qt.resolvedUrl("library.py")).slice(7)),
                        "--verify-scene",uid]
    verifier.running = true
  }
  Process {
    id: verifier
    property string pending: ""
    stdout: StdioCollector {
      onStreamFinished: {
        if (!verifier.pending || verifier.pending !== gallery.uid || !gallery.sceneEnabled) return
        verifier.pending = ""
        const digest = text.trim()
        gallery.manager.sceneCheck(gallery.uid,Model.sceneDigest(digest) ? digest : "")
        if (!Model.sceneDigest(digest)) { gallery.invalidScene = true; return }
        const saved = gallery.manager.prefs.styles[gallery.uid]
        gallery.draft = saved?.sceneRev === digest ? saved
            : Object.assign({},Model.defaults,{sceneRev:digest,values:{}})
        gallery.checkedRevision = digest
      }
    }
  }
  function clearReview() {
    verifier.pending = ""
    verifier.running = false
    checkedRevision = ""
    invalidScene = false
  }
  onSceneEnabledChanged: if (!sceneEnabled) clearReview()
  readonly property string selectionKey: uid+"-"+(selected?.kind || "")
  onSelectionKeyChanged: {
    clearReview()
    draft = manager.prefs.styles[uid] || Model.defaults
    stopPreview()
    advanced = false
  }
  onTargetChanged: chosen = ""
  function adjust(key,value) {
    if (key === "muted" || key === "volume") sampling = false
    const next = Object.assign({}, draft)
    next[key] = value
    draft = next
  }
  function star() { if (uid) manager.save({stars:Model.toggle(manager.prefs.stars,uid)}) }
  function enqueue() {
    if (!uid || !Model.playable(manager.index[uid],manager.prefs)) return
    const queue = Model.toggle(config.queue,uid)
    manager.setOutput(target,{queue, minutes:queue.length > 1 ? config.minutes : 0})
  }
  function select(i) {
    if (i < 0 || i >= results.length) return
    chosen = results[i].uid
    if (results[i].ext === "MP4" && results[i].kind === "motion" && manager.prefs.autoplay !== false && !preview) {
      autoUid = chosen
      startSample()
    }
    grid.positionViewAtIndex(i,GridView.Contain)
  }
  function pin(slot) {
    if (!commit.enabled || !slot) return
    if (!config.rules?.[slot] && Object.keys(config.rules || {}).length >= 256) {
      manager.problem = "ruleLimit"
      return
    }
    chosen = uid
    manager.assign(target,slot,uid,draft)
  }
  function apply() {
    if (!commit.enabled || !commit.visible) return
    manager.apply(target,uid,draft)
    if (view.movie) stopPreview()
  }
  function back() {
    if (settings) settings = false
    else if (detail && narrow) detail = false
    else if (search.text) search.clear()
    else manager.opened = false
  }
  focus: true
  color: ink.background
  border.width: Style.space(2)
  border.color: ink.border
  radius: Style.cornerRadius
  Component.onCompleted: forceActiveFocus()
  MouseArea { anchors.fill: parent }
  Keys.onPressed: event => {
    const key = event.key
    const i = results.indexOf(selected)
    if (key === Qt.Key_Escape) back()
    else if (key === Qt.Key_F && event.modifiers & Qt.ControlModifier) {
      detail = false; settings = false; search.forceActiveFocus()
    } else if (key === Qt.Key_F1) settings = !settings
    else if (key === Qt.Key_F5) manager.retry()
    else if (settings) return
    else if (key === Qt.Key_Down) select(i+grid.columns)
    else if (key === Qt.Key_Up) select(i-grid.columns)
    else if (search.activeFocus) return
    else if (key === Qt.Key_M) { if (!event.isAutoRepeat) manager.toggleMute() }
    else if (key === Qt.Key_N) { if (!event.isAutoRepeat) manager.advance(target) }
    else if (key === Qt.Key_K) { if (!event.isAutoRepeat) manager.manualPause = !manager.manualPause }
    else if (key === Qt.Key_Left) select(i-1)
    else if (key === Qt.Key_Right) select(i+1)
    else if (key === Qt.Key_F) star()
    else if (key === Qt.Key_P) enqueue()
    else if (key === Qt.Key_Space && selected?.kind === "motion") togglePreview()
    else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      if (narrow && !detail) detail = true
      else apply()
    } else return
    event.accepted = true
  }
  component Line: Rectangle {
    Layout.fillWidth: true
    implicitHeight: 1
    color: Util.alpha(gallery.ink.text,0.15)
  }
  component Caption: Label {
    font.pixelSize: Style.font.body
    color: Util.alpha(gallery.ink.text,0.7)
  }
  ColumnLayout {
    anchors.fill: parent
    anchors.margins: gallery.gap*1.6
    spacing: gallery.gap
    RowLayout {
      Layout.fillWidth: true
      spacing: gallery.gap/2
      Label {
        text: "󰋩  Wallpaper Reel"
        font.bold: true
        font.pixelSize: Style.font.heading
        Layout.fillWidth: true
      }
      Action {
        visible: gallery.narrow && gallery.detail && !gallery.settings
        label: gallery.tr.t("back")
        onTriggered: gallery.detail = false
      }
      Action {
        visible: !gallery.narrow
        glyph: "󰝰"
        label: gallery.tr.t("folder")
        filled: true
        onTriggered: gallery.manager.send({folder:true})
      }
      Action {
        visible: !gallery.narrow
        glyph: "󰏌"
        label: gallery.tr.t("browse")
        filled: true
        onTriggered: gallery.workshop()
      }
      Action {
        label: ""
        Accessible.name: gallery.tr.t("settings")
        selected: gallery.settings
        onTriggered: gallery.settings = !gallery.settings
      }
      Action {
        label: ""
        Accessible.name: gallery.tr.t("close")
        onTriggered: gallery.manager.opened = false
      }
    }
    RowLayout {
      visible: !!gallery.manager.error
      Label { Layout.fillWidth: true; text: gallery.tr.t(gallery.manager.error); wrapMode: Text.Wrap }
      Action { label: gallery.tr.t("retry"); onTriggered: gallery.manager.retry() }
    }
    Line {}
    RowLayout {
      visible: !gallery.settings
      Layout.fillHeight: true
      Layout.fillWidth: true
      spacing: gallery.gap*1.5
      ColumnLayout {
        visible: !gallery.narrow || !gallery.detail
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: gallery.gap
        RowLayout {
          Rectangle {
            color: Util.alpha(gallery.ink.text,0.06)
            Layout.fillWidth: true
            implicitHeight: Style.space(36)
            radius: Style.cornerRadius
            border.width: search.activeFocus ? 1 : 0
            border.color: gallery.ink.border
            Label {
              x: gallery.gap; anchors.verticalCenter: parent.verticalCenter
              text: ""
            }
            TextInput {
              id: search
              anchors.verticalCenter: parent.verticalCenter
              x: gallery.gap*3
              width: parent.width-x-gallery.gap
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.subtitle
              color: gallery.ink.text
              selectionColor: gallery.ink.selectedBackground
              clip: true
              maximumLength: 120
              onAccepted: gallery.forceActiveFocus()
              Caption { visible: !search.text; text: gallery.tr.t("search"); width: parent.width }
            }
          }
          Action {
            visible: gallery.filter !== "queue"
            label: gallery.tr.t(gallery.newest ? "recent" : "name")
            glyph: "󰒺"
            onTriggered: gallery.newest = !gallery.newest
          }
        }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(2)
          Repeater {
            model: ["all","motion","still","stars","queue"].concat(gallery.manager.prefs.steam ? ["steam"] : [])
            Action {
              required property string modelData
              selected: gallery.filter === modelData
              label: gallery.tr.t(modelData)
              onTriggered: { gallery.filter = modelData; gallery.forceActiveFocus() }
            }
          }
        }
        GridView {
          id: grid
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          readonly property int columns: Math.max(1,Math.floor(width/Style.space(206)))
          cellWidth: Math.floor(width/columns)
          cellHeight: Math.round((cellWidth-gallery.gap)*9/16)+Style.space(45)
          model: gallery.results
          cacheBuffer: cellHeight
          Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
          onModelChanged: Qt.callLater(() => positionViewAtIndex(Math.max(0,gallery.results.indexOf(gallery.selected)),GridView.Contain))
          delegate: Item {
            id: tile
            required property var modelData
            required property int index
            width: grid.cellWidth-gallery.gap
            height: grid.cellHeight-gallery.gap
            readonly property bool current: gallery.current === modelData.uid && !!gallery.desktop?.prepared
            readonly property bool marked: gallery.uid === modelData.uid
            Job { id: thumb; manager: gallery.manager; row: tile.modelData; mode: "thumb" }
            Rectangle {
              anchors.fill: parent
              color: tile.marked ? gallery.ink.selectedBackground : Util.alpha(gallery.ink.text,hit.containsMouse ? 0.12 : 0.04)
              Behavior on color { ColorAnimation { duration: Style.duration(110) } }
              Rectangle {
                id: poster
                width: parent.width
                height: parent.height-Style.space(32)
                color: Util.alpha(gallery.ink.text,0.06)
                clip: true
                Image {
                  anchors.fill: parent
                  asynchronous: true
                  source: thumb.result?.url || ""
                  fillMode: Image.PreserveAspectCrop
                }
                Caption {
                  anchors.centerIn: parent
                  visible: !thumb.result?.url
                  text: !thumb.result ? "..." : gallery.tr.t("noPreview")
                }
                Rectangle {
                  x: Style.space(7); y: x
                  width: badge.implicitWidth+Style.space(14)
                  height: Style.space(23)
                  visible: tile.current || tile.modelData.kind !== "still"
                  color: "#d4181617"
                  Label {
                    id: badge
                    anchors.centerIn: parent
                    font.pixelSize: Style.font.body
                    color: "white"
                    text: tile.current ? "  "+gallery.tr.t("active") : tile.modelData.kind === "motion"
                        ? "  "+tile.modelData.ext : gallery.tr.t(tile.modelData.kind === "scene" ? "scene" : "unsupported")
                  }
                }
              }
              RowLayout {
                anchors { left: parent.left; right: parent.right; top: poster.bottom; bottom: parent.bottom; margins: Style.space(7) }
                Label { Layout.fillWidth: true; text: tile.modelData.title; font.bold: tile.marked }
                Label { visible: gallery.manager.prefs.stars.includes(tile.modelData.uid); text: ""; color: Commons.Color.accent }
              }
              Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.color: tile.marked ? gallery.ink.border : Util.alpha(gallery.ink.text,0.55)
                border.width: tile.marked ? 2 : hit.containsMouse ? 1 : 0
              }
              MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { gallery.select(tile.index); gallery.detail = true; gallery.forceActiveFocus() }
              }
            }
          }
          Label {
            visible: !grid.count
            width: parent.width*0.85
            anchors.centerIn: parent
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: gallery.tr.t(gallery.manager.loading ? "loading" : gallery.filter === "queue" ? "emptyQueue" :
                  gallery.filter === "steam" && gallery.workshopHint ? gallery.workshopHint :
                  gallery.manager.rows.length ? "noMatches" : "empty")
          }
        }
      }
      Rectangle {
        visible: !gallery.narrow
        Layout.fillHeight: true
        implicitWidth: 1
        color: Util.alpha(gallery.ink.text,0.15)
      }
      ColumnLayout {
        visible: !gallery.narrow || gallery.detail
        Layout.preferredWidth: Style.space(334)
        Layout.fillWidth: gallery.narrow
        Layout.fillHeight: true
        spacing: gallery.gap
        RowLayout {
          Label { text: gallery.tr.t("display"); Layout.fillWidth: true; font.bold: true }
          Action {
            label: gallery.target + (gallery.names.length>1 ? "  󰁔" : "")
            enabled: gallery.names.length>1
            filled: true
            onTriggered: gallery.monitor = gallery.names[(gallery.names.indexOf(gallery.target)+1)%gallery.names.length]
          }
        }
        Flickable {
          id: scroll
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          contentHeight: inspector.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          Controls.ScrollBar.vertical: Controls.ScrollBar {}
          ColumnLayout {
            id: inspector
            width: scroll.width-Style.space(8)
            spacing: gallery.gap
            Rectangle {
              visible: !!gallery.uid
              color: Util.alpha(gallery.ink.text,0.05)
              Layout.fillWidth: true
              readonly property var display: gallery.manager.displays.find(s => s.name === gallery.target)
              readonly property real aspect: display ? display.width/display.height : 16/9
              implicitHeight: Math.min(width/aspect, Style.space(270))
              Job {
                id: projectPoster
                manager: gallery.manager
                row: gallery.inspectorVisible && (view.movie || gallery.scene || gallery.selected?.kind === "unsupported") ? gallery.selected : null
                mode: "thumb"
              }
              Job {
                id: inspection
                manager: gallery.manager
                row: gallery.inspectorVisible && view.movie ? gallery.selected : null
                mode: "inspect"
                onResultChanged: if (result) gallery.startSample()
              }
              Image {
                anchors.fill: parent
                asynchronous: true
                source: !view.movie ? projectPoster.result?.url || "" : ""
                fillMode: Image.PreserveAspectFit
              }
              Surface {
                id: view
                anchors.centerIn: parent
                height: parent.height
                width: Math.min(parent.width,height*parent.aspect)
                manager: gallery.manager
                row: gallery.selected
                options: gallery.draft
                loadMovie: gallery.requested
                sample: gallery.sampling
                poster: projectPoster.result
                dimensions: inspection.result
                paused: !gallery.requested
                quiet: gallery.sampling
              }
              Caption {
                anchors.centerIn: parent
                visible: !view.ready && !projectPoster.result?.url && !(view.movie && gallery.canUse)
                width: parent.width-gallery.gap*2
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: gallery.tr.t(gallery.scene ? "noPreview" : gallery.selected?.kind === "unsupported" ? "blocked" :
                    view.failed ? view.result?.reason || "broken" : "preparing")
              }
              Action {
                visible: view.movie && gallery.canUse && !gallery.loadingMovie
                anchors.centerIn: parent
                label: gallery.preview ? "" : ""
                Accessible.name: gallery.tr.t("preview")
                opacity: gallery.preview && !previewHover.hovered ? 0 : 1
                color: gallery.ink.background
                HoverHandler { id: previewHover }
                onTriggered: gallery.togglePreview()
              }
            }
            Caption {
              Layout.fillWidth: true
              wrapMode: Text.Wrap
              visible: view.movie && (gallery.loadingMovie || view.failed || !!inspection.result?.failed)
              text: view.failed || inspection.result?.failed ? gallery.tr.t(view.result?.reason || inspection.result?.reason || "broken")
                  : gallery.converting ? gallery.tr.t("converting").arg(Commons.I18n.formatNumber(gallery.manager.progress.percent))
                  : gallery.tr.t("starting")
            }
            RowLayout {
              visible: !!gallery.uid
              ColumnLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: gallery.selected?.title || ""; font.bold: true; font.pixelSize: Style.font.title }
                Caption {
                  Layout.fillWidth: true
                  text: (gallery.selected ? gallery.tr.t(gallery.selected.origin) : "") + (gallery.details?.width
                    ? "  /  "+gallery.selected.ext+"  /  "+gallery.details.width+" × "+gallery.details.height : "")
                }
              }
              Action { label: gallery.favorite ? "" : ""; Accessible.name: gallery.tr.t("stars"); onTriggered: gallery.star() }
            }
            Caption {
              visible: gallery.selected?.origin === "steam"
              Layout.fillWidth: true
              wrapMode: Text.Wrap
              text: gallery.tr.t(gallery.invalidScene ? "sceneInvalid" : gallery.scene && !gallery.sceneEnabled ? "sceneDisabled" : gallery.selected?.compat || "nativeMedia")
            }
            Action {
              visible: gallery.sceneEnabled && !gallery.sceneReady
              enabled: !verifier.running
              label: gallery.tr.t(verifier.running ? "verifyingScene" : "verifyScene")
              onTriggered: gallery.verifyScene()
            }
            RowLayout {
              visible: gallery.canUse || gallery.sceneReady
              Repeater {
                model: ["cover","fit","stretch"]
                Action {
                  required property string modelData
                  Layout.fillWidth: true
                  label: gallery.tr.t(modelData)
                  selected: gallery.draft.fit === modelData
                  onTriggered: gallery.adjust("fit",modelData)
                }
              }
            }
            RowLayout {
              visible: gallery.canUse
              Action {
                Layout.fillWidth: true
                label: gallery.tr.t("adjust")
                glyph: "󰒓"
                selected: gallery.advanced
                onTriggered: gallery.advanced = !gallery.advanced
              }
              Action {
                Layout.fillWidth: true
                label: gallery.tr.t(gallery.queued ? "remove" : "add")
                filled: true
                onTriggered: gallery.enqueue()
              }
            }
            Loader {
              Layout.fillWidth: true
              active: gallery.advanced && gallery.canUse
              sourceComponent: Adjustments {
                host: gallery
                audio: !!gallery.details?.audio
                motion: view.movie
                canPanX: view.panX
                canPanY: view.panY
              }
            }
            Action {
              visible: gallery.sceneEnabled && Model.playable(gallery.manager.index[gallery.uid],gallery.manager.prefs)
              label: gallery.tr.t(gallery.queued ? "remove" : "add")
              filled: true
              onTriggered: gallery.enqueue()
            }
            Loader {
              Layout.fillWidth: true
              active: gallery.sceneReady
              sourceComponent: SceneControls { host: gallery }
            }
            Assignments {
              id: automatic
              host: gallery
              available: commit.enabled
              onExpandedChanged: if (expanded) Qt.callLater(gallery.showAssignments)
            }
            Line {}
            RowLayout {
              Label { Layout.fillWidth: true; text: gallery.tr.t("queue")+"  "+gallery.config.queue.length; font.bold: true }
              Action {
                visible: gallery.config.queue.length>0
                label: gallery.tr.t("next")
                onTriggered: gallery.manager.advance(gallery.target)
              }
              Action {
                visible: gallery.config.queue.length>1
                filled: true
                label: gallery.config.minutes ? gallery.tr.t("minutes").arg(gallery.config.minutes) : gallery.tr.t("manual")
                onTriggered: {
                  const steps = [0,1,5,15,30,60]
                  gallery.manager.setOutput(gallery.target,{minutes:steps[(steps.indexOf(gallery.config.minutes)+1)%steps.length]})
                }
              }
            }
            Action {
              visible: gallery.config.queue.length > 1
              selected: !!gallery.config.shuffle
              label: gallery.tr.t("shuffle")
              onTriggered: gallery.manager.setOutput(gallery.target,{shuffle:!selected})
            }
            Caption {
              Layout.fillWidth: true
              wrapMode: Text.Wrap
              visible: gallery.config.queue.length < 2
              text: gallery.tr.t("emptyQueue")
            }
            Action {
              visible: gallery.config.queue.some(k => !gallery.manager.index[k])
              label: gallery.tr.t("clean")
              onTriggered: gallery.manager.setOutput(gallery.target,{queue:gallery.config.queue.filter(k => !!gallery.manager.index[k]), minutes:0})
            }
          }
        }
        RowLayout {
          visible: !!status.reason || !!gallery.desktop?.failed || (!!gallery.current && !gallery.active)
          Label {
            id: status
            Layout.fillWidth: true
            readonly property string reason: gallery.desktop?.pauseReason || gallery.desktop?.soundReason || ""
            text: reason ? gallery.tr.t(reason) : ""
          }
          Action {
            visible: !!gallery.desktop?.failed || !gallery.active
            label: gallery.tr.t("retry")
            onTriggered: gallery.manager.retry()
          }
        }
        Caption {
          Layout.fillWidth: true
          wrapMode: gallery.desktop?.failed ? Text.Wrap : Text.NoWrap
          text: !gallery.current ? gallery.tr.t("native") : !gallery.active ? gallery.tr.t("missing")
              : gallery.manager.progress && gallery.manager.progress.progress.split(":")[1] === gallery.current
                  ? gallery.tr.t("converting").arg(Commons.I18n.formatNumber(gallery.manager.progress.percent))
              : gallery.desktop?.released ? gallery.tr.t("released") : gallery.desktop?.failed ? gallery.tr.t(gallery.desktop.error) : !gallery.desktop?.prepared ? gallery.tr.t("preparing")
              : gallery.tr.t("active")+": "+gallery.active.title
        }
        RowLayout {
          Action {
            enabled: Model.assigned(gallery.config)
            label: gallery.tr.t("restore")
            onTriggered: gallery.manager.setOutput(gallery.target,{current:"",minutes:0,rules:{}})
          }
          Action {
            id: commit
            Layout.fillWidth: true
            selected: true
            label: gallery.tr.t(gallery.scene ? "applyScene" : "apply")
            enabled: (gallery.scene ? gallery.sceneReady : gallery.canUse) && !!gallery.target && gallery.manager.ready
            onTriggered: gallery.apply()
          }
        }
      }
    }
    Flickable {
      id: settingsScroll
      visible: gallery.settings
      Controls.ScrollBar.vertical: Controls.ScrollBar {}
      Layout.fillHeight: true
      Layout.fillWidth: true
      contentHeight: prefs.implicitHeight
      clip: true
      ColumnLayout {
        id: prefs
        width: Math.min(parent.width,Style.space(660))
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: gallery.gap
        Label { text: gallery.tr.t("settings"); font.bold: true; font.pixelSize: Style.font.heading }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(4)
          Repeater {
            model: ["playback","display","sound","schedule","steam","systemTab","keysTab"]
            Action {
              required property string modelData
              label: gallery.tr.t(modelData)
              selected: gallery.section === modelData
              onTriggered: gallery.section = modelData
            }
          }
        }
        Line {}
        Policy { visible: gallery.section === "playback"; Layout.fillWidth: true; manager: gallery.manager }
        DisplaySettings { visible: gallery.section === "display"; Layout.fillWidth: true; host: gallery }
        SystemSettings { visible: gallery.section === "systemTab"; Layout.fillWidth: true; manager: gallery.manager }
        LocationSettings { visible: gallery.section === "schedule"; Layout.fillWidth: true; manager: gallery.manager }
        SoundSettings { visible: gallery.section === "sound"; Layout.fillWidth: true; manager: gallery.manager }
        Action {
          visible: gallery.section === "playback"
          selected: gallery.manager.prefs.saver
          label: (selected ? "  " : "")+gallery.tr.t("saver")
          onTriggered: gallery.manager.save({saver:!gallery.manager.prefs.saver})
        }
        Action {
          visible: gallery.section === "playback"
          label: gallery.tr.t("restoreAll")
          enabled: gallery.manager.applied
          filled: true
          onTriggered: gallery.manager.restore()
        }
        ColumnLayout {
          visible: gallery.section === "steam"
          Layout.fillWidth: true
          spacing: gallery.gap
          Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: gallery.tr.t("rights") }
          Action {
            selected: gallery.manager.prefs.steam
            label: (selected ? "  " : "")+gallery.tr.t("discover")
            onTriggered: {
              gallery.filter = "all"
              gallery.manager.save({steam:!gallery.manager.prefs.steam})
              gallery.manager.refresh()
            }
          }
          Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            visible: !!gallery.workshopHint
            text: visible ? gallery.tr.t(gallery.workshopHint) : ""
          }
          Action {
            visible: gallery.manager.prefs.steam
            enabled: !gallery.manager.loading
            label: gallery.tr.t("rescan")
            onTriggered: gallery.manager.refresh()
          }
          Label {
            Layout.fillWidth: true
            visible: gallery.manager.prefs.steam
            wrapMode: Text.Wrap
            text: gallery.manager.engine ? gallery.tr.t(gallery.manager.engine) : ""
          }
          Label {
            Layout.fillWidth: true
            visible: gallery.manager.prefs.steam
            wrapMode: Text.Wrap
            text: gallery.tr.t("sceneTrust")
          }
          Action {
            visible: gallery.manager.prefs.steam
            selected: !!gallery.manager.prefs.scenes
            enabled: selected || gallery.manager.engine === "sceneReady"
            label: (selected ? "  " : "")+gallery.tr.t("enableScenes")
            onTriggered: gallery.manager.save({scenes:!selected})
          }
        }
        Line {}
        Label { visible: gallery.section === "keysTab"; Layout.fillWidth: true; wrapMode: Text.Wrap; text: gallery.tr.t("keys"); lineHeight: 1.6 }
        Label { visible: gallery.section === "keysTab"; Layout.fillWidth: true; wrapMode: Text.Wrap; text: gallery.tr.t("moreKeys"); lineHeight: 1.6 }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(4)
          Action { label: gallery.tr.t("back"); filled: true; onTriggered: gallery.settings = false }
          Action { visible: gallery.narrow; label: gallery.tr.t("browse"); onTriggered: gallery.workshop() }
          Action { visible: gallery.narrow; label: gallery.tr.t("folder"); onTriggered: gallery.manager.send({folder:true}) }
        }
      }
    }
  }
  function workshop() {
    if (Qt.openUrlExternally("https://steamcommunity.com/app/431960/workshop/")) manager.opened = false
  }
}
