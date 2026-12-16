import QtQuick
import QtTest
import Quickshell
import qs.Commons as Commons
import "plugin" as Plugin

ShellRoot {
  id: host
  Plugin.Reel {
    id: service
    Component.onCompleted: opened = true
  }
  readonly property var gallery: service.gallery
  TestEvent { id: keys }
  property color original
  property int step: -1
  function capture(name) {
    gallery.grabToImage(result => {
      if (!result.saveToFile(Quickshell.env("CAPTURE")+"/"+name+".png")) throw Error("capture")
      host.step++
      timer.restart()
    })
  }
  Timer {
    id: timer
    running: true
    interval: 450
    onTriggered: {
      if (service.error) throw Error(service.error)
      if (host.step < 13 && (service.rows.length !== 12 || service.jobs.some(j => j.key && !j.result))) { restart(); return }
      if (service.jobs.some(j => j.result?.failed)) throw Error("media")
      switch (host.step) {
      case -1:
        gallery.forceActiveFocus()
        const delivered = keys.keyClick(Qt.Key_Right,0,0)
        if (gallery.selected.title !== "Blue Hour") throw Error("arrow navigation "+JSON.stringify([gallery.selected.title,
          gallery.activeFocus,gallery.Window.active,delivered,gallery.results.indexOf(gallery.selected)]))
        keys.keyClick(Qt.Key_Left,0,0)
        if (gallery.selected.title !== "Afterglow") throw Error("selection")
        break
      case 0:
        gallery.star()
        gallery.enqueue()
        gallery.apply()
        gallery.select(1)
        gallery.select(2)
        gallery.select(1)
        break
      case 1:
        if (!gallery.canUse || !gallery.details.audio || !gallery.sampling || !gallery.previewReady ||
            gallery.details.url || !service.jobs.some(j => j.sample && j.row?.uid === gallery.uid &&
                j.result?.method === "encode" && !j.result.audio))
          throw Error("expected a silent, isolated sample and metadata-only inspection")
        gallery.togglePreview()
        if (gallery.requested) throw Error("stop preview")
        gallery.togglePreview()
        if (!gallery.config.current || !service.prefs.stars.length) throw Error("apply")
        gallery.enqueue()
        gallery.star()
        break
      case 2: host.capture("gallery"); return
      case 3:
        if (!gallery.preview || !gallery.draft.muted) throw Error("default audio")
        service.save({audio:Object.assign({},service.prefs.audio,{mute:true})})
        gallery.adjust("muted",false)
        if (!gallery.previewAudio || service.sound.gain !== 0) throw Error("audio focus")
        gallery.adjust("volume",0)
        if (gallery.previewAudio) throw Error("silent preview")
        gallery.adjust("volume",25)
        gallery.adjust("muted",true)
        gallery.advanced = true
        break
      case 4: host.capture("controls"); return
      case 5:
        service.advance(gallery.target)
        if (gallery.config.current !== gallery.uid) throw Error("rotation")
        gallery.monitor = gallery.names.find(n => n !== gallery.target)
        if (gallery.config.current) throw Error("monitor")
        gallery.width = 520
        gallery.detail = false
        break
      case 6: host.capture("compact"); return
      case 7: gallery.settings = true; break
      case 8: host.capture("settings"); return
      case 9:
        gallery.settings = false
        gallery.detail = true
        gallery.adjust("zoom",125)
        gallery.adjust("brightness",10)
        break
      case 10:
        gallery.apply()
        break
      case 11:
        if (service.layers.filter(l => l.prepared).length !== 2) throw Error("dual outputs "+JSON.stringify(
          [gallery.target,gallery.uid,service.prefs.outputs,service.layers.map(l=>[l.connector,l.prepared,l.failed])]))
        if (service.prefs.styles[gallery.uid].zoom !== 125) throw Error("style")
        // Sway has no Hyprland IPC; simulate one small window on the first output.
        const [busy,empty] = service.layers
        busy.clients = [{mapped:true,class:"editor",fullscreen:0,at:[10,10],size:[200,150]}]
        service.save({audio:Object.assign({},service.prefs.audio,{mute:false,windows:"silence"})})
        if (busy.desktopGain !== 0 || empty.desktopGain !== 1 || busy.stopped) throw Error("window audio")
        service.save({pauseOnWindow:true})
        if (!busy.stopped || empty.stopped) throw Error("per-display window pause")
        service.save({apps:[{name:"editor",mode:"allowApp"}]})
        if (busy.stopped || busy.desktopGain !== 1) throw Error("allow app")
        service.save({apps:[{name:"editor",mode:"muteApp"}]})
        if (busy.stopped || busy.desktopGain !== 0) throw Error("mute app")
        busy.clients = []
        if (busy.stopped || busy.desktopGain !== 1) throw Error("empty workspace resume")
        service.save({pauseOnWindow:false})
        service.manualPause = true
        if (!service.layers.every(l => l.stopped)) throw Error("manual pause")
        service.manualPause = false
        gallery.detail = false
        gallery.forceActiveFocus()
        keys.keyClick(Qt.Key_K,0,0)
        if (!service.manualPause) throw Error("pause shortcut")
        keys.keyClick(Qt.Key_K,0,0)
        keys.keyClick(Qt.Key_F,Qt.ControlModifier,0)
        keys.keyClick(Qt.Key_X,0,0)
        if (gallery.results.length !== 0) throw Error("empty search")
        host.original = gallery.color
        Commons.Color.loadColors('background = "#246824"')
        Commons.Color.loadShell("")
        break
      case 12:
        if (gallery.color === host.original) throw Error("live palette")
        service.setOutput(gallery.target,{reactive:true})
        if (!service.sound.reactive) throw Error("audio pulse")
        service.manualPause = true
        if (service.sound.reactive) throw Error("paused audio pulse")
        service.setOutput(gallery.target,{reactive:false})
        service.manualPause = false
        const other = service.rows.find(r => r.kind === "still" && r.uid !== gallery.current)
        service.setOutput(gallery.target,{transition:"blackFade",profile:"performance"})
        if (gallery.desktop.policy.cap !== 0) throw Error("profile")
        service.assign(gallery.target,service.conditions.theme,other.uid,gallery.draft)
        if (gallery.current !== other.uid) throw Error("theme rule")
        Commons.Color.loadColors('background = "'+host.original.toString()+'"')
        service.save({steam:true})
        service.opened = false
        break
      case 13:
        service.opened = true
        break
      case 14:
        if (service.loading) { restart(); return }
        if (service.layers.some(l => !l.prepared)) throw Error("transition")
        gallery.filter = "steam"
        if (gallery.workshopHint || gallery.results.length !== 1) throw Error("Workshop refresh")
        gallery.width = 520
        gallery.settings = true
        gallery.section = "sound"
        break
      case 15: host.capture("sound"); return
      case 16: gallery.section = "schedule"; break
      case 17: host.capture("schedule"); return
      case 18: gallery.section = "steam"; break
      case 19: host.capture("workshop"); return
      case 20:
        gallery.settings = false
        gallery.detail = true
        gallery.filter = "all"
        gallery.automatic.expanded = true
        break
      case 21:
        gallery.showAssignments()
        break
      case 22: host.capture("assignments"); return
      case 23:
        if (service.conditions.online) throw Error("unexpected network")
        service.save({location:{lat:50,lon:14}})
        break
      case 24:
        if (!service.conditions.weather) { restart(); return }
        if (service.conditions.weather !== "rain") throw Error("weather")
        service.save({location:null})
        if (service.conditions.online || service.conditions.weather) throw Error("forget location")
        gallery.settings = true
        gallery.section = "display"
        break
      case 25: host.capture("display"); return
      case 26:
        gallery.section = "systemTab"
        interval = 2700
        break
      case 27:
        interval = 450
        if (!service.measuring || service.cacheBytes <= 0 || !service.layers.some(d => d.measuredFps > 0))
          throw Error("system panel")
        host.capture("system")
        return
      case 28:
        gallery.settings = false
        service.displays = [Quickshell.screens[0]]
        break
      case 29:
        if (service.measuring || service.layers.length !== 1) throw Error("output detach")
        service.displays = Qt.binding(() => Quickshell.screens)
        break
      case 30:
        if (service.layers.length !== 2 || !service.layers.every(l => l.prepared)) { restart(); return }
        service.restore()
        break
      case 31:
        if (service.applied) throw Error("restore")
        // Simulate renderer availability without launching a renderer.
        service.save({steam:true, scenes:true})
        gallery.filter = "all"
        const uid = service.rows.find(r => r.origin === "steam").uid
        service.rows = service.rows.map(r => r.uid !== uid ? r :
            Object.assign({},r,{kind:"scene",compat:"scene",deferred:true}))
        gallery.chosen = uid
        if (!gallery.sceneEnabled || gallery.sceneReady) throw Error("automatic approval")
        gallery.verifyScene()
        gallery.chosen = service.rows[0].uid
        break
      case 32:
        if (gallery.checkedRevision || gallery.invalidScene) throw Error("stale scene result")
        gallery.chosen = service.rows.find(r => r.origin === "steam").uid
        gallery.verifyScene()
        break
      case 33:
        if (gallery.invalidScene) throw Error("scene verification failed")
        if (!gallery.sceneReady) { restart(); return }
        if (gallery.draft.sceneRev.length !== 64 || service.prefs.styles[gallery.uid])
          throw Error("verification should only update the draft")
        service.save({steam:false, scenes:false})
        service.opened = false
        break
      case 34:
        if (service.gallery || service.jobs.length || service.rows.length) throw Error("gallery cleanup")
        console.log("Reel passed")
        Qt.quit()
        return
      }
      host.step++
      restart()
    }
  }
}
