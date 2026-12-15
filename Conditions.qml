import QtQuick
import Quickshell.Io
import qs.Commons as Commons
import "Model.js" as Model

Item {
  id: conditions
  required property var location
  required property bool needed
  property double now: Date.now()
  property var report: null
  readonly property bool online: needed && !!location
  readonly property bool fresh: !!report && now >= report.time && now-report.time < 5400000
  readonly property string weather: fresh ? report.weather : ""
  readonly property string period: Model.period(now, fresh ? report.days : null)
  readonly property string theme: Commons.Color.background.hslLightness >= 0.5 ? "light" : "dark"
  readonly property string coordinates: online ? location.lat+","+location.lon : ""
  onCoordinatesChanged: {
    report = null
    if (fetch.running) fetch.running = false
    if (online) update.restart()
  }
  onNeededChanged: if (needed) now = Date.now()
  Timer {
    interval: 60000
    running: conditions.needed
    repeat: true
    onTriggered: conditions.now = Date.now()
  }
  Timer {
    interval: 1800000
    running: conditions.online
    repeat: true
    onTriggered: update.restart()
  }
  Timer {
    id: update
    interval: 200
    onTriggered: {
      if (!conditions.online) return
      if (fetch.running) { restart(); return }
      fetch.request = conditions.coordinates
      fetch.command = ["curl","-q","--silent","--fail","--max-time","8","--max-filesize","16384",
        "https://api.open-meteo.com/v1/forecast?latitude="+conditions.location.lat+
        "&longitude="+conditions.location.lon+"&current=weather_code&daily=sunrise,sunset"+
        "&past_days=1&forecast_days=2&timeformat=unixtime&timezone=auto"]
      fetch.running = true
    }
  }
  Process {
    id: fetch
    property string request
    stdout: StdioCollector {
      onStreamFinished: {
        if (fetch.request !== conditions.coordinates || !conditions.online) return
        try {
          conditions.now = Date.now()
          const value = Model.forecast(JSON.parse(text),conditions.now)
          if (value) conditions.report = value
        } catch (_) { /* Keep the previous forecast until it expires. */ }
      }
    }
  }
}
